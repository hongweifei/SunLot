/// 向量与引用单元指令校验。

/// 向量指令的结果类型只要求是向量类型：形状由指令自身的 shape 参数与操作数约束保证。
fn is_vector_ty(ty : Ty) -> Bool {
  match ty {
    TVector(_) => true
    _ => false
  }
}

fn vector_lane_scalar_ty(shape : VecShape) -> Ty {
  match shape {
    V128Bits | I64x2 => TInt(I64, Signed)
    I8x16 => TInt(I8, Signed)
    I16x8 => TInt(I16, Signed)
    I32x4 => TInt(I32, Signed)
    F32x4 => TFloat(F32)
    F64x2 => TFloat(F64)
  }
}

fn check_vector_make(
  func : Function,
  result : Int,
  low : Int,
  high : Int,
  msg : String,
) -> Unit raise ValidationError {
  let result_ty = value_type(func, result, msg)
  check(
    is_vector_ty(result_ty),
    msg + "：向量构造结果类型必须为向量类型，实际为 " + ty_name(result_ty) + "。",
  )
  for value in [low, high] {
    let value_ty = value_type(func, value, msg)
    check(
      match value_ty {
        TInt(I64, _) => true
        _ => false
      },
      msg + "：向量构造半部操作数必须为整数64，实际为 " + ty_name(value_ty) + "。",
    )
  }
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
    is_vector_ty(result_ty),
    msg + "：向量广播结果类型必须为向量类型，实际为 " + ty_name(result_ty) + "。",
  )
  let value_ty = value_type(func, value, msg)
  let lane_ty = vector_lane_scalar_ty(shape)
  // 通道标量按位宽判定：MoonBit 的 Byte/UInt16 等无符号通道与同宽有符号通道都可作标量。
  let width_ok = match (shape, value_ty) {
    (I8x16, TInt(I8, _)) => true
    (I16x8, TInt(I16, _)) => true
    (I32x4, TInt(I32, _)) => true
    (I64x2, TInt(I64, _)) => true
    (V128Bits, TInt(I64, _)) => true
    (F32x4, TFloat(F32)) => true
    (F64x2, TFloat(F64)) => true
    _ => false
  }
  check(
    width_ok,
    msg + "：向量[" + vec_shape_name(shape) + "]广播标量必须为 " + ty_name(lane_ty) +
    " 同宽的整数或浮点，实际为 " + ty_name(value_ty) + "。",
  )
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
    ty_equal(vector_ty, TVector(V128Bits)),
    msg + "：向量取半操作数必须为 128 位向量类型，实际为 " + ty_name(vector_ty) + "。",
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

fn check_vector_shape_operand(
  func : Function,
  value : Int,
  shape : VecShape,
  role : String,
  msg : String,
) -> Unit raise ValidationError {
  let actual = value_type(func, value, msg)
  // 128 位向量是 MoonBit `V128` 的擦除表示，任何形状的指令都接受；
  // 已按形状标注的向量则必须与指令形状一致。
  check(
    ty_equal(actual, TVector(shape)) || ty_equal(actual, TVector(V128Bits)),
    msg + "：" + role + "操作数类型必须为向量[" + vec_shape_name(shape) +
    "]或 128 位向量，实际为 " + ty_name(actual) + "。",
  )
}

fn check_vector_binary(
  func : Function,
  op : VectorBinaryOp,
  result : Int,
  lhs : Int,
  rhs : Int,
  shape : VecShape,
  msg : String,
) -> Unit raise ValidationError {
  check(
    vector_binary_supported(op, shape),
    msg + "：向量二元运算“" + vector_binary_name(op) + "”不支持形状[" +
    vec_shape_name(shape) + "]。",
  )
  let result_ty = value_type(func, result, msg)
  check(
    is_vector_ty(result_ty),
    msg + "：向量二元运算结果类型必须为向量类型，实际为 " + ty_name(result_ty) + "。",
  )
  check_vector_shape_operand(func, lhs, shape, "左", msg)
  check_vector_shape_operand(func, rhs, shape, "右", msg)
}

fn check_vector_unary(
  func : Function,
  op : VectorUnaryOp,
  result : Int,
  src : Int,
  shape : VecShape,
  msg : String,
) -> Unit raise ValidationError {
  check(
    vector_unary_supported(op, shape),
    msg + "：向量一元运算“" + vector_unary_name(op) + "”不支持形状[" +
    vec_shape_name(shape) + "]。",
  )
  let result_ty = value_type(func, result, msg)
  check(
    is_vector_ty(result_ty),
    msg + "：向量一元运算结果类型必须为向量类型，实际为 " + ty_name(result_ty) + "。",
  )
  check_vector_shape_operand(func, src, shape, "源", msg)
}

fn check_vector_shift(
  func : Function,
  op : VectorShiftOp,
  result : Int,
  src : Int,
  amount : Int,
  shape : VecShape,
  msg : String,
) -> Unit raise ValidationError {
  check(
    vector_shift_supported(op, shape),
    msg + "：向量移位运算“" + vector_shift_name(op) + "”不支持形状[" +
    vec_shape_name(shape) + "]。",
  )
  let limit = vector_shift_limit(shape)
  check(
    amount >= 0 && amount <= limit,
    msg + "：向量[" + vec_shape_name(shape) + "]移位立即数必须在 0 到 " +
    limit.to_string() + " 之间，实际为 " + amount.to_string() + "。",
  )
  let result_ty = value_type(func, result, msg)
  check(
    is_vector_ty(result_ty),
    msg + "：向量移位结果类型必须为向量类型，实际为 " + ty_name(result_ty) + "。",
  )
  check_vector_shape_operand(func, src, shape, "源", msg)
}

fn check_vector_compare(
  func : Function,
  op : VectorCompareOp,
  result : Int,
  lhs : Int,
  rhs : Int,
  shape : VecShape,
  msg : String,
) -> Unit raise ValidationError {
  check(
    vector_compare_supported(op, shape),
    msg + "：向量比较“" + vector_compare_name(op) + "”不支持形状[" +
    vec_shape_name(shape) + "]。",
  )
  let result_ty = value_type(func, result, msg)
  check(
    is_vector_ty(result_ty),
    msg + "：向量比较结果类型必须为向量类型，实际为 " + ty_name(result_ty) + "。",
  )
  check_vector_shape_operand(func, lhs, shape, "左", msg)
  check_vector_shape_operand(func, rhs, shape, "右", msg)
}

fn check_vector_reduce(
  func : Function,
  op : VectorReduceOp,
  result : Int,
  src : Int,
  shape : VecShape,
  msg : String,
) -> Unit raise ValidationError {
  check(
    vector_reduce_supported(op, shape),
    msg + "：向量规约“" + vector_reduce_name(op) + "”不支持形状[" +
    vec_shape_name(shape) + "]。",
  )
  let expected = if vector_reduce_result_is_bool(op) {
    @ir.TBool
  } else {
    @ir.TInt(@ir.I32, @ir.Signed)
  }
  let result_ty = value_type(func, result, msg)
  check(
    ty_equal(result_ty, expected),
    msg + "：向量规约“" + vector_reduce_name(op) + "”结果类型必须为 " +
    ty_name(expected) + "，实际为 " + ty_name(result_ty) + "。",
  )
  check_vector_shape_operand(func, src, shape, "源", msg)
}

fn check_vector_extract_lane(
  func : Function,
  result : Int,
  vector : Int,
  shape : VecShape,
  lane : Int,
  signed : Bool,
  msg : String,
) -> Unit raise ValidationError {
  let expected = match vector_lane_result_ty(shape, signed) {
    Some(ty) => ty
    None => {
      let mode = if signed { "有符号" } else { "零扩展" }
      raise ValidationError(
        msg + "：向量通道提取“" + mode + "”不支持形状[" +
        vec_shape_name(shape) + "]。",
      )
    }
  }
  let lane_count = vec_shape_lanes(shape)
  check(
    lane >= 0 && lane < lane_count,
    msg + "：向量[" + vec_shape_name(shape) + "]通道下标必须在 0 到 " +
    (lane_count - 1).to_string() + " 之间，实际为 " + lane.to_string() + "。",
  )
  let result_ty = value_type(func, result, msg)
  check(
    ty_equal(result_ty, expected),
    msg + "：向量通道提取结果类型必须为 " + ty_name(expected) + "，实际为 " +
    ty_name(result_ty) + "。",
  )
  check_vector_shape_operand(func, vector, shape, "源", msg)
}

fn check_vector_load(
  func : Function,
  result : Int,
  addr : Int,
  shape : VecShape,
  msg : String,
) -> Unit raise ValidationError {
  let addr_ty = value_type(func, addr, msg)
  check(
    ty_equal(addr_ty, TRawPtr) || is_integer(addr_ty),
    msg + "：向量装载地址操作数必须为原始指针或整数，实际为 " + ty_name(addr_ty) + "。",
  )
  let result_ty = value_type(func, result, msg)
  check(
    is_vector_ty(result_ty),
    msg + "：向量装载结果类型必须为向量类型，实际为 " + ty_name(result_ty) + "。",
  )
}

fn check_vector_store(
  func : Function,
  addr : Int,
  vector : Int,
  shape : VecShape,
  msg : String,
) -> Unit raise ValidationError {
  let addr_ty = value_type(func, addr, msg)
  check(
    ty_equal(addr_ty, TRawPtr) || is_integer(addr_ty),
    msg + "：向量存储地址操作数必须为原始指针或整数，实际为 " + ty_name(addr_ty) + "。",
  )
  check_vector_shape_operand(func, vector, shape, "存储值", msg)
}

fn check_vector_replace_lane(
  func : Function,
  result : Int,
  vector : Int,
  value : Int,
  shape : VecShape,
  lane : Int,
  msg : String,
) -> Unit raise ValidationError {
  check(
    vector_lane_replace_supported(shape),
    msg + "：向量通道替换不支持形状[" + vec_shape_name(shape) + "]。",
  )
  let lane_count = vec_shape_lanes(shape)
  check(
    lane >= 0 && lane < lane_count,
    msg + "：向量[" + vec_shape_name(shape) + "]通道下标必须在 0 到 " +
    (lane_count - 1).to_string() + " 之间，实际为 " + lane.to_string() + "。",
  )
  let result_ty = value_type(func, result, msg)
  check(
    is_vector_ty(result_ty),
    msg + "：向量通道替换结果类型必须为向量类型，实际为 " + ty_name(result_ty) + "。",
  )
  check_vector_shape_operand(func, vector, shape, "源", msg)
  let value_ty = value_type(func, value, msg)
  let (compatible, expected_name) = match shape {
    I8x16 => (match value_ty { TInt(I8, _) => true; _ => false }, "8 位整数")
    I16x8 => (match value_ty { TInt(I16, _) => true; _ => false }, "16 位整数")
    I32x4 => (match value_ty { TInt(I32, _) => true; _ => false }, "32 位整数")
    I64x2 => (match value_ty { TInt(I64, _) => true; _ => false }, "64 位整数")
    F32x4 => (ty_equal(value_ty, TFloat(F32)), "单精度浮点")
    F64x2 => (ty_equal(value_ty, TFloat(F64)), "双精度浮点")
    V128Bits => (false, "通道标量")
  }
  check(
    compatible,
    msg + "：向量[" + vec_shape_name(shape) + "]通道替换标量必须为" +
    expected_name + "，实际为 " + ty_name(value_ty) + "。",
  )
}
