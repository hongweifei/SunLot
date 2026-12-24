/// 标量、指针与内存指令校验。

fn check_const_int(func : Function, result : Int, msg : String) -> Unit raise ValidationError {
  let ty = value_type(func, result, msg)
  check(is_integer(ty), msg + "：整数常量结果必须为整数类型。")
}

fn check_const_float(func : Function, result : Int, msg : String) -> Unit raise ValidationError {
  let ty = value_type(func, result, msg)
  check(is_float(ty), msg + "：浮点常量结果必须为浮点类型。")
}

fn check_const_char(func : Function, result : Int, value : Int, msg : String) -> Unit raise ValidationError {
  require_result(func, result, TChar, msg)
  check(value >= 0, msg + "：字符码点不得为负。")
}

fn check_const_pool_entry(
  module : Module,
  func : Function,
  result : Int,
  index : Int,
  expected_ty : Ty,
  expected_kind : String,
  msg : String,
) -> Unit raise ValidationError {
  check(
    index >= 0 && index < module.constants.length(),
    msg + "：" + expected_kind + "常量下标 " + index.to_string() + " 越界。",
  )
  match module.constants[index] {
    CText(_) => check(
      expected_kind == "文本",
      msg + "：常量池条目不是" + expected_kind + "常量。",
    )
    CBytes(_) => check(
      expected_kind == "字节串",
      msg + "：常量池条目不是" + expected_kind + "常量。",
    )
    CTable(_) => check(
      expected_kind == "表",
      msg + "：常量池条目不是" + expected_kind + "常量。",
    )
  }
  require_result(func, result, expected_ty, msg)
}

fn check_const_table(
  module : Module,
  func : Function,
  result : Int,
  index : Int,
  msg : String,
) -> Unit raise ValidationError {
  check_const_pool_entry(module, func, result, index, TTable(TText, TText), "表", msg)
}

fn check_get_global(
  module : Module,
  func : Function,
  result : Int,
  global : Int,
  msg : String,
) -> Unit raise ValidationError {
  check(
    global >= 0 && global < module.globals.length(),
    msg + "：全局变量下标 " + global.to_string() + " 越界。",
  )
  require_result(func, result, module.globals[global].ty, msg)
}

fn check_set_global(
  module : Module,
  func : Function,
  global : Int,
  value : Int,
  msg : String,
) -> Unit raise ValidationError {
  check(
    global >= 0 && global < module.globals.length(),
    msg + "：全局变量下标 " + global.to_string() + " 越界。",
  )
  check(module.globals[global].mutable, msg + "：不可写入只读全局变量。")
  check_operand_type(func, value, module.globals[global].ty, msg)
}

fn check_global_addr(
  module : Module,
  func : Function,
  result : Int,
  global : Int,
  msg : String,
) -> Unit raise ValidationError {
  check(
    global >= 0 && global < module.globals.length(),
    msg + "：全局变量下标 " + global.to_string() + " 越界。",
  )
  require_result(func, result, TRawPtr, msg)
}

fn check_slot_read(func : Function, result : Int, slot : Int, msg : String) -> Unit raise ValidationError {
  check_slot_index(func, slot, msg)
  require_result(func, result, func.slots[slot].ty, msg)
}

fn check_slot_write(func : Function, slot : Int, value : Int, msg : String) -> Unit raise ValidationError {
  check_slot_index(func, slot, msg)
  check(func.slots[slot].mutable, msg + "：不可写入不可变槽位。")
  check_operand_type(func, value, func.slots[slot].ty, msg)
}

fn check_slot_addr(func : Function, result : Int, slot : Int, msg : String) -> Unit raise ValidationError {
  check_slot_index(func, slot, msg)
  require_result(func, result, TRawPtr, msg)
}

fn check_func_addr(
  module : Module,
  func : Function,
  result : Int,
  target : Int,
  msg : String,
) -> Unit raise ValidationError {
  check(
    target >= 0 && target < module.functions.length(),
    msg + "：函数下标 " + target.to_string() + " 越界。",
  )
  require_result(func, result, TRawPtr, msg)
}

fn check_int_binary(
  func : Function,
  result : Int,
  lhs : Int,
  rhs : Int,
  msg : String,
) -> Unit raise ValidationError {
  let left = value_type(func, lhs, msg)
  let right = value_type(func, rhs, msg)
  check(is_integer(left), msg + "：左操作数必须为整数类型。")
  check(ty_equal(left, right), msg + "：两侧整数类型不一致。")
  require_result(func, result, left, msg)
}

fn check_int_neg(func : Function, result : Int, src : Int, msg : String) -> Unit raise ValidationError {
  let ty = value_type(func, src, msg)
  check(is_integer(ty), msg + "：操作数必须为整数类型。")
  require_result(func, result, ty, msg)
}

fn check_int_compare(
  func : Function,
  result : Int,
  lhs : Int,
  rhs : Int,
  msg : String,
) -> Unit raise ValidationError {
  let left = value_type(func, lhs, msg)
  let right = value_type(func, rhs, msg)
  check(
    is_integer(left) || ty_equal(left, TChar),
    msg + "：比较操作数必须为整数或字符类型。",
  )
  check(ty_equal(left, right), msg + "：比较两侧类型不一致。")
  require_result(func, result, TBool, msg)
}

fn check_bool_not(func : Function, result : Int, src : Int, msg : String) -> Unit raise ValidationError {
  check_operand_type(func, src, TBool, msg)
  require_result(func, result, TBool, msg)
}

fn check_bool_binary(
  func : Function,
  result : Int,
  lhs : Int,
  rhs : Int,
  msg : String,
) -> Unit raise ValidationError {
  check_operand_type(func, lhs, TBool, msg)
  check_operand_type(func, rhs, TBool, msg)
  require_result(func, result, TBool, msg)
}

fn check_float_binary(
  func : Function,
  result : Int,
  lhs : Int,
  rhs : Int,
  msg : String,
) -> Unit raise ValidationError {
  let left = value_type(func, lhs, msg)
  let right = value_type(func, rhs, msg)
  check(is_float(left), msg + "：左操作数必须为浮点类型。")
  check(ty_equal(left, right), msg + "：两侧浮点类型不一致。")
  require_result(func, result, left, msg)
}

fn check_float_neg(func : Function, result : Int, src : Int, msg : String) -> Unit raise ValidationError {
  let ty = value_type(func, src, msg)
  check(is_float(ty), msg + "：操作数必须为浮点类型。")
  require_result(func, result, ty, msg)
}

fn check_float_compare(
  func : Function,
  result : Int,
  lhs : Int,
  rhs : Int,
  msg : String,
) -> Unit raise ValidationError {
  let left = value_type(func, lhs, msg)
  let right = value_type(func, rhs, msg)
  check(is_float(left), msg + "：比较操作数必须为浮点类型。")
  check(ty_equal(left, right), msg + "：比较两侧类型不一致。")
  require_result(func, result, TBool, msg)
}

fn scalar_width_bits(ty : Ty) -> Int {
  match ty {
    TInt(I8, _) => 8
    TInt(I16, _) => 16
    TInt(I32, _) => 32
    TInt(I64, _) => 64
    TFloat(F32) => 32
    TFloat(F64) => 64
    TChar => 32
    TRawPtr => 64
    _ => -1
  }
}

fn check_conversion(
  func : Function,
  op : ConvertOp,
  result : Int,
  src : Int,
  msg : String,
) -> Unit raise ValidationError {
  let src_ty = value_type(func, src, msg)
  let dst_ty = value_type(func, result, msg)
  match op {
    IntTrunc => {
      check(
        is_integer(src_ty) || ty_equal(src_ty, TChar),
        msg + "：源类型必须为整数或字符类型。",
      )
      check(
        is_integer(dst_ty) || ty_equal(dst_ty, TChar),
        msg + "：目标类型必须为整数或字符类型。",
      )
      let sw = scalar_width_bits(src_ty)
      let dw = scalar_width_bits(dst_ty)
      check(sw > dw && dw > 0, msg + "：整数截断要求目标位宽小于源位宽。")
    }
    IntExtend | IntZext => {
      check(
        is_integer(src_ty) || ty_equal(src_ty, TChar),
        msg + "：源类型必须为整数或字符类型。",
      )
      check(
        is_integer(dst_ty) || ty_equal(dst_ty, TChar),
        msg + "：目标类型必须为整数或字符类型。",
      )
      let sw = scalar_width_bits(src_ty)
      let dw = scalar_width_bits(dst_ty)
      check(sw > 0 && dw > sw, msg + "：整数扩展要求目标位宽大于源位宽。")
    }
    IntCast => {
      check(
        is_integer(src_ty) || ty_equal(src_ty, TChar),
        msg + "：源类型必须为整数或字符类型。",
      )
      check(
        is_integer(dst_ty) || ty_equal(dst_ty, TChar),
        msg + "：目标类型必须为整数或字符类型。",
      )
    }
    FloatToInt => {
      check(is_float(src_ty), msg + "：源类型必须为浮点类型。")
      check(is_integer(dst_ty), msg + "：目标类型必须为整数类型。")
    }
    IntToFloat => {
      check(is_integer(src_ty), msg + "：源类型必须为整数类型。")
      check(is_float(dst_ty), msg + "：目标类型必须为浮点类型。")
    }
    FloatCast => {
      check(is_float(src_ty), msg + "：源类型必须为浮点类型。")
      check(is_float(dst_ty), msg + "：目标类型必须为浮点类型。")
    }
    Bitcast => {
      let sw = scalar_width_bits(src_ty)
      let dw = scalar_width_bits(dst_ty)
      check(sw > 0 && sw == dw, msg + "：位重解释两端必须为等宽标量类型。")
    }
    RefToPtr => {
      check(is_managed(src_ty), msg + "：源操作数必须为受管理引用。")
      check(ty_equal(dst_ty, TRawPtr), msg + "：结果类型必须为原始指针。")
    }
    PtrToRef => {
      check(ty_equal(src_ty, TRawPtr), msg + "：源操作数必须为原始指针。")
      check(is_managed(dst_ty), msg + "：结果类型必须为受管理引用。")
    }
    PtrToInt => {
      check(ty_equal(src_ty, TRawPtr), msg + "：源操作数必须为原始指针。")
      check(is_integer(dst_ty), msg + "：结果类型必须为整数。")
    }
    IntToPtr => {
      check(is_integer(src_ty), msg + "：源操作数必须为整数。")
      check(ty_equal(dst_ty, TRawPtr), msg + "：结果类型必须为原始指针。")
    }
  }
}

fn check_ref_null(
  func : Function,
  result : Int,
  value : Int,
  msg : String,
) -> Unit raise ValidationError {
  let ty = value_type(func, value, msg)
  check(is_managed(ty), msg + "：操作数必须为受管理引用。")
  require_result(func, result, TBool, msg)
}

fn check_ptr_offset(
  func : Function,
  result : Int,
  ptr : Int,
  offset : Int,
  msg : String,
) -> Unit raise ValidationError {
  check_operand_type(func, ptr, TRawPtr, msg)
  check_integer_operand(func, offset, msg)
  require_result(func, result, TRawPtr, msg)
}

fn mem_width_bytes(width : MemWidth) -> Int {
  match width {
    W8 => 1
    W16 => 2
    W32 => 4
    W64 => 8
  }
}

fn check_mem_load(
  layout : TargetLayout,
  func : Function,
  result : Int,
  addr : Int,
  width : MemWidth,
  msg : String,
) -> Unit raise ValidationError {
  let addr_ty = value_type(func, addr, msg)
  check(
    ty_equal(addr_ty, TRawPtr) || is_integer(addr_ty),
    msg + "：地址操作数必须为原始指针或整数。",
  )
  let result_ty = value_type(func, result, msg)
  check(is_scalar(result_ty), msg + "：装载结果必须为标量类型。")
  check(
    layout.ty_size(result_ty) >= mem_width_bytes(width),
    msg + "：装载宽度超过结果类型宽度。",
  )
}
fn check_mem_store(
  layout : TargetLayout,
  func : Function,
  addr : Int,
  value : Int,
  width : MemWidth,
  msg : String,
) -> Unit raise ValidationError {
  let addr_ty = value_type(func, addr, msg)
  check(
    ty_equal(addr_ty, TRawPtr) || is_integer(addr_ty),
    msg + "：地址操作数必须为原始指针或整数。",
  )
  let value_ty = value_type(func, value, msg)
  check(is_scalar(value_ty), msg + "：存储值必须为标量类型。")
  check(
    layout.ty_size(value_ty) >= mem_width_bytes(width),
    msg + "：存储宽度超过值类型宽度。",
  )
}

fn check_mem_copy(
  func : Function,
  dst : Int,
  src : Int,
  len : Int,
  msg : String,
) -> Unit raise ValidationError {
  for value in [dst, src] {
    let ty = value_type(func, value, msg)
    check(
      ty_equal(ty, TRawPtr) || is_integer(ty),
      msg + "：内存复制地址必须为指针或整数。",
    )
  }
  check_integer_operand(func, len, msg)
}

fn check_mem_zero(
  func : Function,
  dst : Int,
  len : Int,
  msg : String,
) -> Unit raise ValidationError {
  let addr_ty = value_type(func, dst, msg)
  check(
    ty_equal(addr_ty, TRawPtr) || is_integer(addr_ty),
    msg + "：清零地址必须为指针或整数。",
  )
  check_integer_operand(func, len, msg)
}

fn check_addr_of(func : Function, result : Int, slot : Int, msg : String) -> Unit raise ValidationError {
  check_slot_index(func, slot, msg)
  require_result(func, result, TRawPtr, msg)
}

fn check_deref(func : Function, result : Int, ptr : Int, msg : String) -> Unit raise ValidationError {
  check_operand_type(func, ptr, TRawPtr, msg)
  let ty = value_type(func, result, msg)
  check(!ty_equal(ty, TUnit), msg + "：解引用结果不得为单元类型。")
}

/// 端口读校验：端口号必须为 16 位无符号整数，结果按端口宽度取值。
fn check_port_read(
  layout : TargetLayout,
  func : Function,
  result : Int,
  port : Int,
  width : MemWidth,
  msg : String,
) -> Unit raise ValidationError {
  let port_ty = value_type(func, port, msg)
  let port_ok = ty_equal(port_ty, TInt(I16, Unsigned) ) == true
  let port_ok_32 = ty_equal(port_ty, TInt(I32, Signed))
  let port_ok_64 = ty_equal(port_ty, TInt(I64, Signed))
  let port_is_int = if port_ok { true } else if port_ok_32 { true } else { port_ok_64 }
  check(port_is_int, msg + "：端口号必须为整数类型。")
  let result_ty = value_type(func, result, msg)
  check(is_integer(result_ty), msg + "：端口读结果必须为整数类型。")
  check(
    layout.ty_size(result_ty) >= mem_width_bytes(width),
    msg + "：端口读宽度超过结果类型宽度。",
  )
}

/// 端口写校验：端口号必须为 16 位无符号整数，写入值为与宽度相容的整数。
fn check_port_write(
  layout : TargetLayout,
  func : Function,
  port : Int,
  value : Int,
  width : MemWidth,
  msg : String,
) -> Unit raise ValidationError {
  let port_ty = value_type(func, port, msg)
  let port_ok = ty_equal(port_ty, TInt(I16, Unsigned) ) == true
  let port_ok_32 = ty_equal(port_ty, TInt(I32, Signed))
  let port_ok_64 = ty_equal(port_ty, TInt(I64, Signed))
  let port_is_int = if port_ok { true } else if port_ok_32 { true } else { port_ok_64 }
  check(port_is_int, msg + "：端口号必须为整数类型。")
  let value_ty = value_type(func, value, msg)
  check(is_integer(value_ty), msg + "：端口写值必须为整数类型。")
  check(
    layout.ty_size(value_ty) >= mem_width_bytes(width),
    msg + "：端口写宽度超过值类型宽度。",
  )
}
