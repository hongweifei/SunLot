/// 128 位向量运算的统一合法性表与形状属性。
///
/// 校验器与两架构后端共用本表的判定，避免各自维护分叉的支持矩阵；
/// 未列入本表的运算与形状组合在任何目标上都必须被校验明确拒绝。

/// 返回整数通道形状的通道位宽；非整数形状返回 0。
pub fn vector_int_lane_bits(shape : VecShape) -> Int {
  match shape {
    I8x16 => 8
    I16x8 => 16
    I32x4 => 32
    I64x2 => 64
    _ => 0
  }
}

/// 判断形状是否为整数通道向量。
pub fn is_vector_int_shape(shape : VecShape) -> Bool {
  vector_int_lane_bits(shape) > 0
}

/// 判断形状是否为浮点通道向量。
pub fn is_vector_float_shape(shape : VecShape) -> Bool {
  match shape {
    F32x4 | F64x2 => true
    _ => false
  }
}

/// 判断二元向量运算与形状的组合是否受支持。
///
/// 位掩码运算对任意形状按 128 位位模式执行；加、减在全部整数形状与浮点形状受支持；
/// 乘法在全部整数形状与浮点形状受支持；除法仅浮点形状；
/// 有符号/无符号极值在全部整数形状受支持；浮点极值与伪极值仅浮点形状。
pub fn vector_binary_supported(op : VectorBinaryOp, shape : VecShape) -> Bool {
  match op {
    VecAnd | VecOr | VecXor | VecAndNot => true
    VecAdd | VecSub =>
      is_vector_int_shape(shape) || is_vector_float_shape(shape)
    VecMul =>
      is_vector_int_shape(shape) || is_vector_float_shape(shape)
    VecDiv => is_vector_float_shape(shape)
    VecMinS | VecMinU | VecMaxS | VecMaxU =>
      is_vector_int_shape(shape)
    VecMinF | VecMaxF | VecPMinF | VecPMaxF => is_vector_float_shape(shape)
  }
}

/// 判断一元向量运算与形状的组合是否受支持。
///
/// 按位取反对全部向量形状执行；取负与绝对值在整数形状（按通道位宽）
/// 与浮点形状（清除/翻转符号位）受支持。
pub fn vector_unary_supported(op : VectorUnaryOp, shape : VecShape) -> Bool {
  match op {
    VecNot => true
    VecNeg | VecAbs => is_vector_int_shape(shape) || is_vector_float_shape(shape)
  }
}

/// 判断移位向量运算与形状的组合是否受支持。
pub fn vector_shift_supported(op : VectorShiftOp, shape : VecShape) -> Bool {
  let _ = op
  is_vector_int_shape(shape)
}

/// 返回移位立即数的合法上限（含通道位宽减一）；非整数形状返回 0。
pub fn vector_shift_limit(shape : VecShape) -> Int {
  let bits = vector_int_lane_bits(shape)
  if bits > 0 {
    bits - 1
  } else {
    0
  }
}

/// 判断比较向量运算与形状的组合是否受支持。
///
/// 整数形状支持相等、不等与按符号性的六种大小谓词（含 64 位整数通道）；
/// 浮点形状支持相等、不等与四种有序大小谓词。
pub fn vector_compare_supported(op : VectorCompareOp, shape : VecShape) -> Bool {
  match op {
    VecEq | VecNe => is_vector_int_shape(shape) || is_vector_float_shape(shape)
    VecLtS | VecLeS | VecGtS | VecGeS => is_vector_int_shape(shape)
    VecLtU | VecLeU | VecGtU | VecGeU => is_vector_int_shape(shape)
    VecLt | VecLe | VecGt | VecGe => is_vector_float_shape(shape)
  }
}

/// 判断比较运算是否区分整数符号性。
pub fn vector_compare_is_signed_order(op : VectorCompareOp) -> Bool {
  match op {
    VecLtS | VecLeS | VecGtS | VecGeS => true
    _ => false
  }
}

/// 判断比较运算是否使用无符号整数大小谓词。
pub fn vector_compare_is_unsigned_order(op : VectorCompareOp) -> Bool {
  match op {
    VecLtU | VecLeU | VecGtU | VecGeU => true
    _ => false
  }
}

/// 判断比较运算是否为浮点大小谓词。
pub fn vector_compare_is_float_order(op : VectorCompareOp) -> Bool {
  match op {
    VecLt | VecLe | VecGt | VecGe => true
    _ => false
  }
}

/// 返回比较运算的类别：0 为相等/不等，1 为大小比较谓词。
pub fn vector_compare_class(op : VectorCompareOp) -> Int {
  match op {
    VecEq | VecNe => 0
    _ => 1
  }
}

/// 返回可提取/替换通道的位宽；位型形状与非通道形状返回 0。
pub fn vector_lane_bits(shape : VecShape) -> Int {
  match shape {
    I8x16 => 8
    I16x8 => 16
    I32x4 | F32x4 => 32
    I64x2 | F64x2 => 64
    _ => 0
  }
}

/// 判断形状是否支持通道提取/替换；位型形状 v128 没有命名通道。
pub fn vector_lane_supported(shape : VecShape) -> Bool {
  vector_lane_bits(shape) > 0
}

/// 返回通道提取结果的标量类型；不受支持或浮点指定符号扩展时返回空。
pub fn vector_lane_result_ty(shape : VecShape, signed : Bool) -> Ty? {
  match shape {
    I8x16 => Some(TInt(I8, if signed { Signed } else { Unsigned }))
    I16x8 => Some(TInt(I16, if signed { Signed } else { Unsigned }))
    I32x4 => Some(TInt(I32, if signed { Signed } else { Unsigned }))
    I64x2 => Some(TInt(I64, if signed { Signed } else { Unsigned }))
    F32x4 => if signed { None } else { Some(TFloat(F32)) }
    F64x2 => if signed { None } else { Some(TFloat(F64)) }
    V128Bits => None
  }
}

/// 判断通道提取的符号模式与形状组合是否受支持。
pub fn vector_lane_extract_supported(shape : VecShape, signed : Bool) -> Bool {
  vector_lane_result_ty(shape, signed) is Some(_)
}

/// 判断形状是否支持通道替换。
pub fn vector_lane_replace_supported(shape : VecShape) -> Bool {
  vector_lane_supported(shape)
}

/// 返回规约运算按通道解释的位宽：位型形状按 16 个 8 位字节通道解释。
pub fn vector_reduce_lane_bits(shape : VecShape) -> Int {
  match shape {
    V128Bits | I8x16 => 8
    I16x8 => 16
    I32x4 => 32
    I64x2 => 64
    _ => 0
  }
}

/// 判断规约向量运算与形状的组合是否受支持。
///
/// 任意各位真对任意向量形状受支持；全真与位掩码对整数通道形状
/// 以及按字节通道解释的位型形状受支持。
pub fn vector_reduce_supported(op : VectorReduceOp, shape : VecShape) -> Bool {
  match op {
    VecAnyTrue => true
    VecAllTrue | VecBitmask => vector_reduce_lane_bits(shape) > 0
  }
}

/// 规约结果类型是否为布尔。
pub fn vector_reduce_result_is_bool(op : VectorReduceOp) -> Bool {
  match op {
    VecAnyTrue | VecAllTrue => true
    VecBitmask => false
  }
}

/// 判断二元向量运算是否满足交换律（作用于同一形状且结果不依赖操作数次序）。
pub fn vector_binary_is_commutative(op : VectorBinaryOp) -> Bool {
  match op {
    VecAnd | VecOr | VecXor | VecMinS | VecMinU | VecMaxS | VecMaxU => true
    _ => false
  }
}

/// 判断二元向量运算是否在整数形状上满足交换律。
pub fn vector_binary_is_int_commutative(op : VectorBinaryOp, shape : VecShape) -> Bool {
  if is_vector_float_shape(shape) {
    return false
  }
  match op {
    VecAdd | VecAnd | VecOr | VecXor | VecMinS | VecMinU | VecMaxS | VecMaxU => true
    VecMul => vector_int_lane_bits(shape) > 0
    _ => false
  }
}

/// 返回向量二元运算的中文名称。
pub fn vector_binary_name(op : VectorBinaryOp) -> String {
  match op {
    VecAdd => "向量加"
    VecSub => "向量减"
    VecMul => "向量乘"
    VecDiv => "向量除"
    VecAnd => "向量位与"
    VecOr => "向量位或"
    VecXor => "向量位异或"
    VecAndNot => "向量与非"
    VecMinS => "向量有符号最小"
    VecMinU => "向量无符号最小"
    VecMaxS => "向量有符号最大"
    VecMaxU => "向量无符号最大"
    VecMinF => "向量浮点最小"
    VecMaxF => "向量浮点最大"
    VecPMinF => "向量浮点伪最小"
    VecPMaxF => "向量浮点伪最大"
  }
}

/// 返回向量一元运算的中文名称。
pub fn vector_unary_name(op : VectorUnaryOp) -> String {
  match op {
    VecNeg => "向量取负"
    VecAbs => "向量绝对值"
    VecNot => "向量位非"
  }
}

/// 返回向量移位运算的中文名称。
pub fn vector_shift_name(op : VectorShiftOp) -> String {
  match op {
    VecShl => "向量左移"
    VecShrS => "向量算术右移"
    VecShrU => "向量逻辑右移"
  }
}

/// 返回向量比较运算的中文名称。
pub fn vector_compare_name(op : VectorCompareOp) -> String {
  match op {
    VecEq => "向量相等"
    VecNe => "向量不等"
    VecLtS => "向量有符号小于"
    VecLeS => "向量有符号小于等于"
    VecGtS => "向量有符号大于"
    VecGeS => "向量有符号大于等于"
    VecLtU => "向量无符号小于"
    VecLeU => "向量无符号小于等于"
    VecGtU => "向量无符号大于"
    VecGeU => "向量无符号大于等于"
    VecLt => "向量浮点小于"
    VecLe => "向量浮点小于等于"
    VecGt => "向量浮点大于"
    VecGe => "向量浮点大于等于"
  }
}

/// 返回向量规约运算的中文名称。
pub fn vector_reduce_name(op : VectorReduceOp) -> String {
  match op {
    VecAnyTrue => "向量任意位为真"
    VecAllTrue => "向量全真"
    VecBitmask => "向量位掩码"
  }
}
