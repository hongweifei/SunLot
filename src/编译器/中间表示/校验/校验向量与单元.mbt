/// 向量与引用单元指令校验。

fn check_vector_make(
  func : Function,
  result : Int,
  low : Int,
  high : Int,
  msg : String,
) -> Unit raise ValidationError {
  let result_ty = value_type(func, result, msg)
  check(
    ty_equal(result_ty, TVector(V128Bits)),
    msg + "：向量构造结果类型必须为 128 位向量，实际为 " + ty_name(result_ty) + "。",
  )
  check_integer_operand(func, low, msg)
  check_integer_operand(func, high, msg)
}

fn check_vector_splat(
  func : Function,
  result : Int,
  value : Int,
  shape : VecShape,
  msg : String,
) -> Unit raise ValidationError {
  let result_ty = value_type(func, result, msg)
  check(
    ty_equal(result_ty, TVector(shape)),
    msg + "：向量广播结果类型必须为向量[" + vec_shape_name(shape) + "]，实际为 " +
    ty_name(result_ty) + "。",
  )
  let value_ty = value_type(func, value, msg)
  match shape {
    V128Bits =>
      check(
        match value_ty {
          TInt(I64, _) => true
          _ => false
        },
        msg + "：通用向量广播标量必须为整数64，实际为 " + ty_name(value_ty) + "。",
      )
    I8x16 | I16x8 | I32x4 | I64x2 =>
      check(is_integer(value_ty), msg + "：整数通道向量广播标量必须为整数类型。")
    F32x4 | F64x2 =>
      check(is_float(value_ty), msg + "：浮点通道向量广播标量必须为浮点类型。")
  }
}

fn check_vector_half_extract(
  func : Function,
  result : Int,
  vector : Int,
  half : VectorHalf,
  msg : String,
) -> Unit raise ValidationError {
  let _ = half
  let vector_ty = value_type(func, vector, msg)
  check(
    is_vector(vector_ty),
    msg + "：向量取半操作数必须为向量类型，实际为 " + ty_name(vector_ty) + "。",
  )
  let result_ty = value_type(func, result, msg)
  check(
    match result_ty {
      TInt(I64, _) => true
      _ => false
    },
    msg + "：向量取半结果必须为整数64，实际为 " + ty_name(result_ty) + "。",
  )
}

fn check_ref_cell_new(
  func : Function,
  result : Int,
  value : Int,
  msg : String,
) -> Unit raise ValidationError {
  let result_ty = value_type(func, result, msg)
  let inner = match result_ty {
    TRefCell(inner) => inner
    _ =>
      raise ValidationError(
        msg + "：新建引用单元结果必须为引用单元类型，实际为 " + ty_name(result_ty) + "。",
      )
  }
  check_operand_compatible(func, value, inner, msg)
}

fn check_ref_cell_get(
  func : Function,
  result : Int,
  cell : Int,
  msg : String,
) -> Unit raise ValidationError {
  let cell_ty = value_type(func, cell, msg)
  let inner = match cell_ty {
    TRefCell(inner) => inner
    _ =>
      raise ValidationError(
        msg + "：读取引用单元操作数必须为引用单元类型，实际为 " + ty_name(cell_ty) + "。",
      )
  }
  require_result_compatible(func, result, inner, msg)
}

fn check_ref_cell_set(
  func : Function,
  cell : Int,
  value : Int,
  msg : String,
) -> Unit raise ValidationError {
  let cell_ty = value_type(func, cell, msg)
  let inner = match cell_ty {
    TRefCell(inner) => inner
    _ =>
      raise ValidationError(
        msg + "：写入引用单元操作数必须为引用单元类型，实际为 " + ty_name(cell_ty) + "。",
      )
  }
  check_operand_compatible(func, value, inner, msg)
}
