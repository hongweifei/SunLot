/// 聚合、文本、容器、枚举、错误与闭包指令校验。

fn check_count_operand(func : Function, value : Int, msg : String) -> Unit raise ValidationError {
  let ty = value_type(func, value, msg)
  check(is_integer(ty), msg + "：数量操作数必须为整数类型。")
}

fn check_index_operand(func : Function, value : Int, msg : String) -> Unit raise ValidationError {
  check_count_operand(func, value, msg)
}

fn check_alloc(
  module : Module,
  func : Function,
  result : Int,
  type_id : TypeId,
  msg : String,
) -> Unit raise ValidationError {
  let typed_id = type_id
  let desc = require_type_desc(module, typed_id, msg)
  let result_ty = value_type(func, result, msg)
  check(is_managed(result_ty), msg + "：分配结果必须为受管理引用。")
  match desc.kind {
    KStruct =>
      check(
        ty_equal(result_ty, TStruct(typed_id)),
        msg + "：结构体分配结果类型与类型编号不匹配。",
      )
    KEnum =>
      check(
        ty_equal(result_ty, TEnum(typed_id)),
        msg + "：枚举分配结果类型与类型编号不匹配。",
      )
    KError =>
      check(
        ty_equal(result_ty, TError(Some(typed_id))),
        msg + "：错误分配结果类型与类型编号不匹配。",
      )
    _ => ()
  }
}

fn check_object_type_id(
  func : Function,
  result : Int,
  object : Int,
  msg : String,
) -> Unit raise ValidationError {
  let ty = value_type(func, object, msg)
  check(is_managed(ty), msg + "：对象类型标识操作数必须为受管理引用。")
  require_integer_result(func, result, msg)
}

fn check_struct_new(
  module : Module,
  func : Function,
  result : Int,
  type_id : TypeId,
  fields : Array[Int],
  msg : String,
) -> Unit raise ValidationError {
  let typed_id = type_id
  let desc = require_type_kind(module, typed_id, KStruct, msg)
  require_result(func, result, TStruct(typed_id), msg)
  check(
    fields.length() == desc.fields.length(),
    msg + "：结构体“" + desc.name + "”构造字段数量应为 " +
    desc.fields.length().to_string() + "，实际为 " + fields.length().to_string() + "。",
  )
  for i in 0..<fields.length() {
    check_operand_compatible(func, fields[i], desc.fields[i].ty, msg)
  }
}

fn check_struct_get(
  module : Module,
  func : Function,
  result : Int,
  object : Int,
  field : Int,
  msg : String,
) -> Unit raise ValidationError {
  let object_ty = value_type(func, object, msg)
  let type_id = match object_ty {
    TStruct(id) => id
    _ =>
      raise ValidationError(
        msg + "：结构取字段对象必须为结构体类型，实际为 " + ty_name(object_ty) + "。",
      )
  }
  let desc = require_type_kind(module, type_id, KStruct, msg)
  let info = require_struct_field(desc, field, msg)
  require_result_compatible(func, result, info.ty, msg)
}

fn check_struct_set(
  module : Module,
  func : Function,
  object : Int,
  field : Int,
  value : Int,
  msg : String,
) -> Unit raise ValidationError {
  let object_ty = value_type(func, object, msg)
  let type_id = match object_ty {
    TStruct(id) => id
    _ =>
      raise ValidationError(
        msg + "：结构置字段对象必须为结构体类型，实际为 " + ty_name(object_ty) + "。",
      )
  }
  let desc = require_type_kind(module, type_id, KStruct, msg)
  let info = require_struct_field(desc, field, msg)
  check(info.mutable, msg + "：不可写入不可变结构体字段“" + info.name + "”。")
  check_operand_compatible(func, value, info.ty, msg)
}

fn check_array_new(func : Function, result : Int, len : Int, msg : String) -> Unit raise ValidationError {
  check_count_operand(func, len, msg)
  let result_ty = value_type(func, result, msg)
  check(
    match result_ty {
      TArray(_) => true
      _ => false
    },
    msg + "：新建数组结果必须为数组类型。",
  )
}

fn check_array_get(
  func : Function,
  result : Int,
  array : Int,
  index : Int,
  msg : String,
) -> Unit raise ValidationError {
  let array_ty = value_type(func, array, msg)
  let elem = match array_ty {
    TArray(elem) => elem
    _ =>
      raise ValidationError(
        msg + "：数组取对象必须为数组类型，实际为 " + ty_name(array_ty) + "。",
      )
  }
  check_index_operand(func, index, msg)
  require_result_compatible(func, result, elem, msg)
}

fn check_array_set(
  func : Function,
  array : Int,
  index : Int,
  value : Int,
  msg : String,
) -> Unit raise ValidationError {
  let array_ty = value_type(func, array, msg)
  let elem = match array_ty {
    TArray(elem) => elem
    _ => raise ValidationError(
      msg + "：数组置对象必须为数组类型，实际为 " + ty_name(array_ty) + "。",
    )
  }
  check_index_operand(func, index, msg)
  check_operand_compatible(func, value, elem, msg)
}

fn check_array_len(func : Function, result : Int, array : Int, msg : String) -> Unit raise ValidationError {
  let array_ty = value_type(func, array, msg)
  check(
    match array_ty {
      TArray(_) => true
      _ => false
    },
    msg + "：数组长度对象必须为数组类型。",
  )
  require_integer_result(func, result, msg)
}

fn check_array_grow(func : Function, array : Int, capacity : Int, msg : String) -> Unit raise ValidationError {
  let array_ty = value_type(func, array, msg)
  check(
    match array_ty {
      TArray(_) => true
      _ => false
    },
    msg + "：数组扩容对象必须为数组类型。",
  )
  check_count_operand(func, capacity, msg)
}

fn check_fixed_array_new(
  func : Function,
  result : Int,
  len : Int,
  msg : String,
) -> Unit raise ValidationError {
  check_count_operand(func, len, msg)
  let result_ty = value_type(func, result, msg)
  check(
    match result_ty {
      TFixedArray(_, _) => true
      _ => false
    },
    msg + "：新建定长数组结果必须为定长数组类型。",
  )
}

fn check_fixed_array_get(
  func : Function,
  result : Int,
  array : Int,
  index : Int,
  msg : String,
) -> Unit raise ValidationError {
  let array_ty = value_type(func, array, msg)
  let elem = match array_ty {
    TFixedArray(elem, _) => elem
    _ =>
      raise ValidationError(
        msg + "：定长数组取对象必须为定长数组类型，实际为 " + ty_name(array_ty) + "。",
      )
  }
  check_index_operand(func, index, msg)
  require_result_compatible(func, result, elem, msg)
}

fn check_fixed_array_set(
  func : Function,
  array : Int,
  index : Int,
  value : Int,
  msg : String,
) -> Unit raise ValidationError {
  let array_ty = value_type(func, array, msg)
  let elem = match array_ty {
    TFixedArray(elem, _) => elem
    _ =>
      raise ValidationError(
        msg + "：定长数组置对象必须为定长数组类型，实际为 " + ty_name(array_ty) + "。",
      )
  }
  check_index_operand(func, index, msg)
  check_operand_compatible(func, value, elem, msg)
}

fn check_fixed_array_len(
  func : Function,
  result : Int,
  array : Int,
  msg : String,
) -> Unit raise ValidationError {
  let array_ty = value_type(func, array, msg)
  check(
    match array_ty {
      TFixedArray(_, _) => true
      _ => false
    },
    msg + "：定长数组长度对象必须为定长数组类型。",
  )
  require_integer_result(func, result, msg)
}

fn check_string_new(func : Function, result : Int, len : Int, msg : String) -> Unit raise ValidationError {
  check_count_operand(func, len, msg)
  require_result(func, result, TText, msg)
}

fn check_text_len(func : Function, result : Int, text : Int, msg : String) -> Unit raise ValidationError {
  check_operand_type(func, text, TText, msg)
  require_integer_result(func, result, msg)
}

fn check_text_code_unit_at(
  func : Function,
  result : Int,
  text : Int,
  index : Int,
  msg : String,
) -> Unit raise ValidationError {
  check_operand_type(func, text, TText, msg)
  check_index_operand(func, index, msg)
  require_integer_result(func, result, msg)
}

fn check_text_concat(
  func : Function,
  result : Int,
  left : Int,
  right : Int,
  msg : String,
) -> Unit raise ValidationError {
  check_operand_type(func, left, TText, msg)
  check_operand_type(func, right, TText, msg)
  require_result(func, result, TText, msg)
}

fn check_text_slice(
  func : Function,
  result : Int,
  text : Int,
  start : Int,
  len : Int,
  msg : String,
) -> Unit raise ValidationError {
  check_operand_type(func, text, TText, msg)
  check_index_operand(func, start, msg)
  check_count_operand(func, len, msg)
  require_result(func, result, TText, msg)
}

fn check_bytes_new(func : Function, result : Int, len : Int, msg : String) -> Unit raise ValidationError {
  check_count_operand(func, len, msg)
  require_result(func, result, TBytes, msg)
}

fn check_bytes_len(func : Function, result : Int, bytes : Int, msg : String) -> Unit raise ValidationError {
  check_operand_type(func, bytes, TBytes, msg)
  require_integer_result(func, result, msg)
}

fn check_bytes_byte_at(
  func : Function,
  result : Int,
  bytes : Int,
  index : Int,
  msg : String,
) -> Unit raise ValidationError {
  check_operand_type(func, bytes, TBytes, msg)
  check_index_operand(func, index, msg)
  require_integer_result(func, result, msg)
}

fn check_table_new(func : Function, result : Int, len : Int, msg : String) -> Unit raise ValidationError {
  check_count_operand(func, len, msg)
  let result_ty = value_type(func, result, msg)
  check(
    match result_ty {
      TTable(_, _) => true
      _ => false
    },
    msg + "：新建表结果必须为表类型。",
  )
}

fn check_table_get(
  func : Function,
  result : Int,
  table : Int,
  key : Int,
  msg : String,
) -> Unit raise ValidationError {
  let table_ty = value_type(func, table, msg)
  let (key_ty, value_ty) = match table_ty {
    TTable(k, v) => (k, v)
    _ =>
      raise ValidationError(
        msg + "：表取对象必须为表类型，实际为 " + ty_name(table_ty) + "。",
      )
  }
  check_operand_compatible(func, key, key_ty, msg)
  require_result_compatible(func, result, value_ty, msg)
}

fn check_table_contains(
  func : Function,
  result : Int,
  table : Int,
  key : Int,
  msg : String,
) -> Unit raise ValidationError {
  let table_ty = value_type(func, table, msg)
  let key_ty = match table_ty {
    TTable(k, _) => k
    _ =>
      raise ValidationError(
        msg + "：表包含对象必须为表类型，实际为 " + ty_name(table_ty) + "。",
      )
  }
  check_operand_compatible(func, key, key_ty, msg)
  require_result(func, result, TBool, msg)
}

fn check_map_new(func : Function, result : Int, capacity : Int, msg : String) -> Unit raise ValidationError {
  check_count_operand(func, capacity, msg)
  let result_ty = value_type(func, result, msg)
  check(
    match result_ty {
      TMap(_, _) => true
      _ => false
    },
    msg + "：新建映射结果必须为映射类型。",
  )
}

fn check_map_get(
  func : Function,
  result : Int,
  map : Int,
  key : Int,
  msg : String,
) -> Unit raise ValidationError {
  let map_ty = value_type(func, map, msg)
  let (key_ty, value_ty) = match map_ty {
    TMap(k, v) => (k, v)
    _ =>
      raise ValidationError(
        msg + "：映射取对象必须为映射类型，实际为 " + ty_name(map_ty) + "。",
      )
  }
  check_operand_compatible(func, key, key_ty, msg)
  require_result_compatible(func, result, value_ty, msg)
}

fn check_map_set(
  func : Function,
  map : Int,
  key : Int,
  value : Int,
  msg : String,
) -> Unit raise ValidationError {
  let map_ty = value_type(func, map, msg)
  let (key_ty, value_ty) = match map_ty {
    TMap(k, v) => (k, v)
    _ =>
      raise ValidationError(
        msg + "：映射置对象必须为映射类型，实际为 " + ty_name(map_ty) + "。",
      )
  }
  check_operand_compatible(func, key, key_ty, msg)
  check_operand_compatible(func, value, value_ty, msg)
}

fn check_map_remove(func : Function, map : Int, key : Int, msg : String) -> Unit raise ValidationError {
  let map_ty = value_type(func, map, msg)
  let key_ty = match map_ty {
    TMap(k, _) => k
    _ =>
      raise ValidationError(
        msg + "：映射删除对象必须为映射类型，实际为 " + ty_name(map_ty) + "。",
      )
  }
  check_operand_compatible(func, key, key_ty, msg)
}

fn check_map_len(func : Function, result : Int, map : Int, msg : String) -> Unit raise ValidationError {
  let map_ty = value_type(func, map, msg)
  check(
    match map_ty {
      TMap(_, _) => true
      _ => false
    },
    msg + "：映射长度对象必须为映射类型。",
  )
  require_integer_result(func, result, msg)
}

fn check_map_iter(func : Function, result : Int, map : Int, msg : String) -> Unit raise ValidationError {
  let map_ty = value_type(func, map, msg)
  check(
    match map_ty {
      TMap(_, _) => true
      _ => false
    },
    msg + "：映射迭代对象必须为映射类型。",
  )
  let result_ty = value_type(func, result, msg)
  check(
    is_managed(result_ty) || ty_equal(result_ty, TRawPtr),
    msg + "：映射迭代结果必须为受管理引用或原始指针。",
  )
}

fn check_tuple_new(
  func : Function,
  result : Int,
  elems : Array[Int],
  msg : String,
) -> Unit raise ValidationError {
  let result_ty = value_type(func, result, msg)
  let elem_tys = match result_ty {
    TTuple(tys) => tys
    _ =>
      raise ValidationError(
        msg + "：新建元组结果必须为元组类型，实际为 " + ty_name(result_ty) + "。",
      )
  }
  check(
    elems.length() == elem_tys.length(),
    msg + "：元组元素数量应为 " + elem_tys.length().to_string() + "，实际为 " +
    elems.length().to_string() + "。",
  )
  for i in 0..<elems.length() {
    check_operand_compatible(func, elems[i], elem_tys[i], msg)
  }
}

fn check_tuple_get(
  func : Function,
  result : Int,
  tuple : Int,
  index : Int,
  msg : String,
) -> Unit raise ValidationError {
  let tuple_ty = value_type(func, tuple, msg)
  let elem_tys = match tuple_ty {
    TTuple(tys) => tys
    _ =>
      raise ValidationError(
        msg + "：元组取对象必须为元组类型，实际为 " + ty_name(tuple_ty) + "。",
      )
  }
  check(
    index >= 0 && index < elem_tys.length(),
    msg + "：元组字段索引 " + index.to_string() + " 越界，共 " +
    elem_tys.length().to_string() + " 个元素。",
  )
  require_result_compatible(func, result, elem_tys[index], msg)
}

fn check_tuple_len(func : Function, result : Int, tuple : Int, msg : String) -> Unit raise ValidationError {
  let tuple_ty = value_type(func, tuple, msg)
  check(
    match tuple_ty {
      TTuple(_) => true
      _ => false
    },
    msg + "：元组长度对象必须为元组类型。",
  )
  require_integer_result(func, result, msg)
}

fn check_enum_new(
  module : Module,
  func : Function,
  result : Int,
  type_id : TypeId,
  tag : Int,
  payload : Array[Int],
  msg : String,
) -> Unit raise ValidationError {
  let typed_id = type_id
  let desc = require_type_kind(module, typed_id, KEnum, msg)
  require_result(func, result, TEnum(typed_id), msg)
  let item = find_enum_case(desc, tag, msg)
  check(
    payload.length() == item.payload.length(),
    msg + "：枚举构造子“" + item.name + "”载荷数量应为 " +
    item.payload.length().to_string() + "，实际为 " + payload.length().to_string() + "。",
  )
  for i in 0..<payload.length() {
    check_operand_compatible(func, payload[i], item.payload[i], msg)
  }
}

fn check_enum_tag(
  module : Module,
  func : Function,
  result : Int,
  value : Int,
  msg : String,
) -> Unit raise ValidationError {
  let value_ty = value_type(func, value, msg)
  let type_id = match value_ty {
    TEnum(id) => id
    _ =>
      raise ValidationError(
        msg + "：枚举判别子操作数必须为枚举类型，实际为 " + ty_name(value_ty) + "。",
      )
  }
  ignore(require_type_kind(module, type_id, KEnum, msg))
  require_integer_result(func, result, msg)
}

fn check_enum_payload(
  module : Module,
  func : Function,
  result : Int,
  value : Int,
  index : Int,
  msg : String,
) -> Unit raise ValidationError {
  let value_ty = value_type(func, value, msg)
  let type_id = match value_ty {
    TEnum(id) => id
    _ =>
      raise ValidationError(
        msg + "：枚举载荷操作数必须为枚举类型，实际为 " + ty_name(value_ty) + "。",
      )
  }
  let desc = require_type_kind(module, type_id, KEnum, msg)
  let max_len = enum_max_payload(desc)
  check(
    index >= 0 && index < max_len,
    msg + "：枚举载荷索引 " + index.to_string() + " 越界，最大载荷长度 " +
    max_len.to_string() + "。",
  )
  let result_ty = value_type(func, result, msg)
  check(
    enum_payload_accepts(desc, index, result_ty),
    msg + "：枚举“" + desc.name + "”载荷索引 " + index.to_string() +
    " 不存在兼容结果类型 " + ty_name(result_ty) + " 的构造子。",
  )
}

fn check_enum_payload_set(
  module : Module,
  func : Function,
  object : Int,
  index : Int,
  value : Int,
  msg : String,
) -> Unit raise ValidationError {
  let object_ty = value_type(func, object, msg)
  let type_id = match object_ty {
    TEnum(id) => id
    _ =>
      raise ValidationError(
        msg + "：枚举置载荷对象必须为枚举类型，实际为 " + ty_name(object_ty) + "。",
      )
  }
  let desc = require_type_kind(module, type_id, KEnum, msg)
  let max_len = enum_max_payload(desc)
  check(
    index >= 0 && index < max_len,
    msg + "：枚举载荷索引 " + index.to_string() + " 越界，最大载荷长度 " +
    max_len.to_string() + "。",
  )
  let value_ty = value_type(func, value, msg)
  check(
    enum_payload_accepts(desc, index, value_ty),
    msg + "：枚举“" + desc.name + "”载荷索引 " + index.to_string() +
    " 不存在兼容写入类型 " + ty_name(value_ty) + " 的构造子。",
  )
}

fn error_payload_storage(actual : Ty) -> Bool {
  if is_scalar(actual) || is_managed(actual) {
    return true
  }
  match actual {
    TTuple(_) => true
    _ => false
  }
}

fn error_payload_accepts(desc : TypeDesc, actual : Ty) -> Bool {
  if desc.cases.length() == 0 {
    return error_payload_storage(actual)
  }
  for item in desc.cases {
    match item.payload.length() {
      0 => {
        if is_integer(actual) || ty_equal(actual, TUnit) {
          return true
        }
      }
      1 => {
        if ty_compatible(item.payload[0], actual) {
          return true
        }
      }
      _ => {
        if ty_compatible(TTuple(item.payload), actual) {
          return true
        }
      }
    }
  }
  false
}

fn check_error_new(
  module : Module,
  func : Function,
  result : Int,
  type_id : Int,
  code : Int,
  message : Int,
  payload : Int,
  msg : String,
) -> Unit raise ValidationError {
  check(type_id >= 0, msg + "：错误类型标识不得为负。")
  let result_ty = value_type(func, result, msg)
  let desc = match result_ty {
    TError(Some(id)) => Some(require_type_kind(module, id, KError, msg))
    TError(None) => None
    _ =>
      raise ValidationError(
        msg + "：新建错误结果必须为错误类型，实际为 " + ty_name(result_ty) + "。",
      )
  }
  check_operand_type(func, code, TText, msg + "：错误文本代码")
  check_operand_type(func, message, TText, msg + "：错误消息")
  let payload_ty = value_type(func, payload, msg)
  check(!ty_equal(payload_ty, TUnit), msg + "：错误载荷不得为单元类型。")
  match desc {
    Some(info) =>
      check(
        error_payload_accepts(info, payload_ty),
        msg + "：错误载荷类型 " + ty_name(payload_ty) +
        " 与错误构造子定义不兼容。",
      )
    None => check(
      error_payload_storage(payload_ty),
      msg + "：错误载荷类型 " + ty_name(payload_ty) + " 不可承载错误数据。",
    )
  }
}

fn check_error_type_id(
  func : Function,
  result : Int,
  error : Int,
  msg : String,
) -> Unit raise ValidationError {
  let err_ty = value_type(func, error, msg)
  check(
    match err_ty {
      TError(_) => true
      _ => false
    },
    msg + "：错误类型标识操作数必须为错误类型。",
  )
  require_integer_result(func, result, msg)
}

fn check_error_code(
  func : Function,
  result : Int,
  error : Int,
  msg : String,
) -> Unit raise ValidationError {
  let err_ty = value_type(func, error, msg)
  check(
    match err_ty {
      TError(_) => true
      _ => false
    },
    msg + "：错误代码操作数必须为错误类型。",
  )
  require_result(func, result, TText, msg)
}

fn check_error_message(
  func : Function,
  result : Int,
  error : Int,
  msg : String,
) -> Unit raise ValidationError {
  let err_ty = value_type(func, error, msg)
  check(
    match err_ty {
      TError(_) => true
      _ => false
    },
    msg + "：错误消息操作数必须为错误类型。",
  )
  require_result(func, result, TText, msg)
}

fn check_error_payload(
  module : Module,
  func : Function,
  result : Int,
  error : Int,
  msg : String,
) -> Unit raise ValidationError {
  let err_ty = value_type(func, error, msg)
  let desc = match err_ty {
    TError(Some(id)) => Some(require_type_kind(module, id, KError, msg))
    TError(None) => None
    _ =>
      raise ValidationError(
        msg + "：错误载荷操作数必须为错误类型，实际为 " + ty_name(err_ty) + "。",
      )
  }
  let result_ty = value_type(func, result, msg)
  match desc {
    Some(info) => check(
      error_payload_accepts(info, result_ty),
      msg + "：错误载荷结果类型 " + ty_name(result_ty) +
      " 与错误构造子定义不兼容。",
    )
    None => check(
      error_payload_storage(result_ty),
      msg + "：错误载荷结果必须为标量、受管理引用或元组类型。",
    )
  }
}

fn check_closure_new(
  module : Module,
  func : Function,
  result : Int,
  target : Int,
  env : Int,
  msg : String,
) -> Unit raise ValidationError {
  let result_ty = value_type(func, result, msg)
  let (params, ret, errors) = match result_ty {
    TFunc(params, ret, errors) => (params, ret, errors)
    _ =>
      raise ValidationError(
        msg + "：新建值函数结果必须为函数类型，实际为 " + ty_name(result_ty) + "。",
      )
  }
  check_operand_type(func, env, TRawPtr, msg)
  check(
    target >= 0 && target < module.functions.length(),
    msg + "：闭包入口函数下标 " + target.to_string() + " 越界。",
  )
  let callee = module.functions[target]
  check(
    callee.params.length() == params.length() + 1,
    msg + "：闭包入口函数参数数量应为 " + (params.length() + 1).to_string() +
    "，实际为 " + callee.params.length().to_string() + "。",
  )
  check(
    ty_equal(callee.params[0].ty, TRawPtr),
    msg + "：闭包入口函数首个参数必须为环境原始指针。",
  )
  for i in 0..<params.length() {
    check(
      ty_equal(callee.params[i + 1].ty, params[i]),
      msg + "：闭包入口函数第 " + (i + 1).to_string() + " 个参数类型与函数类型不匹配。",
    )
  }
  let expected_ret = if errors.length() > 0 {
    @ir.TErrorResult(ret, errors)
  } else {
    ret
  }
  check(
    ty_equal(callee.ret_ty, expected_ret),
    msg + "：闭包入口函数返回类型应为 " + ty_name(expected_ret) + "，实际为 " +
    ty_name(callee.ret_ty) + "。",
  )
  check(
    ty_errors_equal(callee.error_types, errors),
    msg + "：闭包入口函数错误效应与函数类型不匹配。",
  )
}

fn check_closure_field(
  func : Function,
  result : Int,
  closure : Int,
  msg : String,
) -> Unit raise ValidationError {
  let closure_ty = value_type(func, closure, msg)
  check(
    match closure_ty {
      TFunc(_, _, _) => true
      _ => false
    },
    msg + "：值函数字段操作数必须为函数类型。",
  )
  require_result(func, result, TRawPtr, msg)
}
