/// 128 位向量机器码传递的 x86_64 后端测试。

fn make_vector_identity_module() -> @ir.Module {
  let b = @ir.new_func_builder("向量传参", "sunlot_向量传参", @ir.CInternal)
  b.set_return_type(@ir.TVector(@ir.V128Bits))
  let p = b.add_param("向量", @ir.TVector(@ir.V128Bits))
  let v = b.new_value(@ir.TVector(@ir.V128Bits))
  b.emit(@ir.instr_slot_read(v, p))
  b.emit(@ir.instr_return(v))
  let m = @ir.new_module("向量测试")
  ignore(m.add_function(b.finish()))
  m.with_entry(0)
}

test "x86_64 向量：传参与返回使用连续两寄存器" {
  let module = make_vector_identity_module()
  let vr = @verify.validate_module(module)
  if !vr.通过 {
    abort(vr.诊断列表[0].message)
  }
  let compiled = compile_module(module)
  assert_true(compiled.code.length() > 0)
  assert_true(compiled.functions[0].frame_size >= 48)
  // 序言 mov [rbp+disp], rdi/rsi 保存两半；返回 mov rax/rdx, [rbp+disp] 装入两半。
  let code = compiled.code
  let mut rdi_count = 0
  let mut rsi_count = 0
  let mut rax_count = 0
  let mut rdx_count = 0
  for i in 0..<(code.length() - 2) {
    if code[i].to_int() == 0x48 && code[i + 1].to_int() == 0x89 &&
      code[i + 2].to_int() == 0xBD {
      rdi_count = rdi_count + 1
    }
    if code[i].to_int() == 0x48 && code[i + 1].to_int() == 0x89 &&
      code[i + 2].to_int() == 0xB5 {
      rsi_count = rsi_count + 1
    }
    if code[i].to_int() == 0x48 && code[i + 1].to_int() == 0x8B &&
      code[i + 2].to_int() == 0x85 {
      rax_count = rax_count + 1
    }
    if code[i].to_int() == 0x48 && code[i + 1].to_int() == 0x8B &&
      code[i + 2].to_int() == 0x95 {
      rdx_count = rdx_count + 1
    }
  }
  assert_true(rdi_count >= 1 && rsi_count >= 1)
  assert_true(rax_count >= 1 && rdx_count >= 1)
}

test "x86_64 向量：块参数交换保持原值" {
  let b = @ir.new_func_builder("向量块传参", "sunlot_向量块传参", @ir.CInternal)
  b.set_return_type(@ir.TVector(@ir.V128Bits))
  let p0 = b.add_param("甲", @ir.TVector(@ir.V128Bits))
  let p1 = b.add_param("乙", @ir.TVector(@ir.V128Bits))
  let v0 = b.new_value(@ir.TVector(@ir.V128Bits))
  b.emit(@ir.instr_slot_read(v0, p0))
  let v1 = b.new_value(@ir.TVector(@ir.V128Bits))
  b.emit(@ir.instr_slot_read(v1, p1))
  let swap_block = b.add_block("交换")
  let bp0 = b.add_block_param(swap_block, @ir.TVector(@ir.V128Bits))
  let _bp1 = b.add_block_param(swap_block, @ir.TVector(@ir.V128Bits))
  b.emit(@ir.instr_jump(swap_block, [v1, v0]))
  b.set_block(swap_block)
  b.emit(@ir.instr_return(bp0))
  let m = @ir.new_module("向量块测试")
  ignore(m.add_function(b.finish()))
  let module = m.with_entry(0)
  let vr = @verify.validate_module(module)
  if !vr.通过 {
    abort(vr.诊断列表[0].message)
  }
  let compiled = compile_module(module)
  assert_true(compiled.code.length() > 0)
}

test "x86_64 向量：条件跳转传递块参数" {
  let b = @ir.new_func_builder("向量条件块传参", "sunlot_向量条件块传参", @ir.CInternal)
  b.set_return_type(@ir.TVector(@ir.V128Bits))
  let p = b.add_param("条件", @ir.TBool)
  let cond = b.new_value(@ir.TBool)
  b.emit(@ir.instr_slot_read(cond, p))
  let low = b.new_value(@ir.ty_i64())
  b.emit(@ir.instr_const_int(low, 5L))
  let high = b.new_value(@ir.ty_i64())
  b.emit(@ir.instr_const_int(high, 6L))
  let vec = b.new_value(@ir.TVector(@ir.V128Bits))
  b.emit(@ir.instr_vector_make(vec, low, high))
  let then_block = b.add_block("真")
  let bp = b.add_block_param(then_block, @ir.TVector(@ir.V128Bits))
  let else_block = b.add_block("假")
  b.emit(@ir.instr_cond_jump(cond, then_block, [vec], else_block, [vec]))
  b.set_block(then_block)
  b.emit(@ir.instr_return(bp))
  b.set_block(else_block)
  let bp_else = b.add_block_param(else_block, @ir.TVector(@ir.V128Bits))
  b.emit(@ir.instr_return(bp_else))
  let m = @ir.new_module("向量条件块测试")
  ignore(m.add_function(b.finish()))
  let module = m.with_entry(0)
  let vr = @verify.validate_module(module)
  if !vr.通过 {
    abort(vr.诊断列表[0].message)
  }
  let compiled = compile_module(module)
  assert_true(compiled.code.length() > 0)
}

test "x86_64 向量：全局变量读写十六字节" {
  let b = @ir.new_func_builder("向量全局", "sunlot_向量全局", @ir.CInternal)
  b.set_return_type(@ir.TVector(@ir.V128Bits))
  let low = b.new_value(@ir.ty_i64())
  b.emit(@ir.instr_const_int(low, 1L))
  let high = b.new_value(@ir.ty_i64())
  b.emit(@ir.instr_const_int(high, 2L))
  let v = b.new_value(@ir.TVector(@ir.V128Bits))
  b.emit(@ir.instr_vector_make(v, low, high))
  b.emit(@ir.instr_set_global(@ir.GlobalId::from_int(0), v))
  let out = b.new_value(@ir.TVector(@ir.V128Bits))
  b.emit(@ir.instr_get_global(out, @ir.GlobalId::from_int(0)))
  b.emit(@ir.instr_return(out))
  let m = @ir.new_module("向量全局测试")
  ignore(
    m.add_global({
      name: "全局向量",
      ty: @ir.TVector(@ir.V128Bits),
      mutable: true,
      root: false,
      has_init: true,
      init_int: 7L,
      line: 1,
      col: 1,
    }),
  )
  ignore(m.add_function(b.finish()))
  let module = m.with_entry(0)
  assert_true(@verify.validate_module(module).通过)
  let data = @backend.build_data(module)
  assert_true(data.global_offsets[0] >= data.readonly_end)
  assert_true(data.global_offsets[0] % 16 == 0)
  assert_true(data.data.length() >= data.global_offsets[0] + 16)
  let compiled = compile_module(module)
  assert_true(compiled.code.length() > 0)
}

test "x86_64 向量：整数参数占满后向量使用栈单元" {
  let b = @ir.new_func_builder("向量溢出", "sunlot_向量溢出", @ir.CInternal)
  b.set_return_type(@ir.TVector(@ir.V128Bits))
  for i in 0..<8 {
    ignore(b.add_param("整数" + i.to_string(), @ir.ty_i64()))
  }
  let vp = b.add_param("向量", @ir.TVector(@ir.V128Bits))
  let v = b.new_value(@ir.TVector(@ir.V128Bits))
  b.emit(@ir.instr_slot_read(v, vp))
  b.emit(@ir.instr_return(v))
  let m = @ir.new_module("向量溢出测试")
  ignore(m.add_function(b.finish()))
  let module = m.with_entry(0)
  let vr = @verify.validate_module(module)
  if !vr.通过 {
    abort(vr.诊断列表[0].message)
  }
  let compiled = compile_module(module)
  assert_true(compiled.code.length() > 0)
}

test "x86_64 向量：调用返回两半写入结果槽" {
  let m = @ir.new_module("向量调用测试")
  let cb = @ir.new_func_builder("向量返回", "sunlot_向量返回", @ir.CInternal)
  let cp = cb.add_param("参数向量", @ir.TVector(@ir.V128Bits))
  let cvp = cb.new_value(@ir.TVector(@ir.V128Bits))
  cb.emit(@ir.instr_slot_read(cvp, cp))
  cb.set_return_type(@ir.TVector(@ir.V128Bits))
  let low = cb.new_value(@ir.ty_i64())
  cb.emit(@ir.instr_const_int(low, 3L))
  let high = cb.new_value(@ir.ty_i64())
  cb.emit(@ir.instr_const_int(high, 4L))
  let v = cb.new_value(@ir.TVector(@ir.V128Bits))
  cb.emit(@ir.instr_vector_make(v, low, high))
  cb.emit(@ir.instr_return(v))
  let callee = m.add_function(cb.finish())
  let b = @ir.new_func_builder("向量调用", "sunlot_向量调用", @ir.CInternal)
  b.set_return_type(@ir.TVector(@ir.V128Bits))
  let p = b.add_param("向量", @ir.TVector(@ir.V128Bits))
  let arg = b.new_value(@ir.TVector(@ir.V128Bits))
  b.emit(@ir.instr_slot_read(arg, p))
  let result = b.new_value(@ir.TVector(@ir.V128Bits))
  b.emit(@ir.instr_call(callee, [arg], result))
  b.emit(@ir.instr_return(result))
  ignore(m.add_function(b.finish()))
  let module = m.with_entry(1)
  let vr = @verify.validate_module(module)
  if !vr.通过 {
    abort(vr.诊断列表[0].message)
  }
  let compiled = compile_module(module)
  assert_true(compiled.code.length() > 0)
}


test "x86_64 向量：广播覆盖整数与浮点通道形状" {
  let cases : Array[(@ir.VecShape, @ir.Ty)] = [
    (@ir.V128Bits, @ir.ty_i64()),
    (@ir.I8x16, @ir.TInt(@ir.I8, @ir.Signed)),
    (@ir.I16x8, @ir.TInt(@ir.I16, @ir.Signed)),
    (@ir.I32x4, @ir.ty_i32()),
    (@ir.I64x2, @ir.ty_i64()),
    (@ir.F32x4, @ir.TFloat(@ir.F32)),
    (@ir.F64x2, @ir.ty_f64()),
  ]
  for entry in cases {
    let shape = entry.0
    let lane_ty = entry.1
    let b = @ir.new_func_builder("向量广播", "sunlot_向量广播", @ir.CInternal)
    b.set_return_type(@ir.TVector(shape))
    let scalar = b.new_value(lane_ty)
    if lane_ty is @ir.TFloat(_) {
      b.emit(@ir.instr_const_float(scalar, 2.5))
    } else {
      b.emit(@ir.instr_const_int(scalar, 0x1234L))
    }
    let vec = b.new_value(@ir.TVector(shape))
    b.emit(@ir.instr_vector_splat(vec, scalar, shape))
    b.emit(@ir.instr_return(vec))
    let m = @ir.new_module("向量广播测试")
    ignore(m.add_function(b.finish()))
    let module = m.with_entry(0)
    let vr = @verify.validate_module(module)
    if !vr.通过 {
      abort(vr.诊断列表[0].message)
    }
    let compiled = compile_module(module)
    assert_true(compiled.code.length() > 0)
  }
}

fn x86_has_bytes(code : Array[Byte], pattern : Array[Int]) -> Bool {
  if pattern.length() == 0 || pattern.length() > code.length() {
    return false
  }
  for i in 0..=(code.length() - pattern.length()) {
    let mut same = true
    for j in 0..<pattern.length() {
      if code[i + j].to_int() != pattern[j] {
        same = false
        break
      }
    }
    if same {
      return true
    }
  }
  false
}

fn x86_vector_binary_module(
  op : @ir.VectorBinaryOp,
  shape : @ir.VecShape,
) -> @ir.Module raise {
  let b = @ir.new_func_builder("向量二元", "sunlot_向量二元", @ir.CInternal)
  b.set_return_type(@ir.TVector(shape))
  let p0 = b.add_param("甲", @ir.TVector(shape))
  let p1 = b.add_param("乙", @ir.TVector(shape))
  let a = b.new_value(@ir.TVector(shape))
  b.emit(@ir.instr_slot_read(a, p0))
  let c = b.new_value(@ir.TVector(shape))
  b.emit(@ir.instr_slot_read(c, p1))
  let r = b.new_value(@ir.TVector(shape))
  b.emit(@ir.instr_vector_binary(op, r, a, c, shape))
  b.emit(@ir.instr_return(r))
  let m = @ir.new_module("向量二元")
  ignore(m.add_function(b.finish()))
  m.with_entry(0)
}

test "x86_64 向量：二元运算族覆盖各形状并生成目标指令" {
  let cases : Array[(@ir.VectorBinaryOp, @ir.VecShape, Array[Int])] = [
    (@ir.VecAnd, @ir.V128Bits, [0x66, 0x0F, 0xDB, 0xC1]),
    (@ir.VecOr, @ir.I16x8, [0x66, 0x0F, 0xEB, 0xC1]),
    (@ir.VecXor, @ir.F64x2, [0x66, 0x0F, 0xEF, 0xC1]),
    (@ir.VecAndNot, @ir.I8x16, [0x66, 0x0F, 0xDF, 0xC8]),
    (@ir.VecAdd, @ir.I8x16, [0x66, 0x0F, 0xFC, 0xC1]),
    (@ir.VecAdd, @ir.F32x4, [0x0F, 0x58, 0xC1]),
    (@ir.VecSub, @ir.I64x2, [0x66, 0x0F, 0xFB, 0xC1]),
    (@ir.VecSub, @ir.F64x2, [0x66, 0x0F, 0x5C, 0xC1]),
    (@ir.VecMul, @ir.I8x16, [0x66, 0x0F, 0xD5, 0xD3]),
    (@ir.VecMul, @ir.I16x8, [0x66, 0x0F, 0xD5, 0xC1]),
    (@ir.VecMul, @ir.I32x4, [0x66, 0x0F, 0x38, 0x40, 0xC1]),
    (@ir.VecMul, @ir.F64x2, [0x66, 0x0F, 0x59, 0xC1]),
    (@ir.VecMinS, @ir.I64x2, [0x66, 0x0F, 0x38, 0x37, 0xD1]),
    (@ir.VecMaxU, @ir.I64x2, [0x66, 0x0F, 0x38, 0x37, 0xEC]),
    (@ir.VecMinF, @ir.F32x4, [0x0F, 0xC2, 0xD1, 0x00]),
    (@ir.VecMaxF, @ir.F64x2, [0x66, 0x0F, 0xC2, 0xD1, 0x00]),
    (@ir.VecPMinF, @ir.F32x4, [0x0F, 0xC2, 0xD0, 0x01]),
    (@ir.VecPMaxF, @ir.F64x2, [0x66, 0x0F, 0xC2, 0xD1, 0x01]),
    (@ir.VecDiv, @ir.F32x4, [0x0F, 0x5E, 0xC1]),
    (@ir.VecMinS, @ir.I8x16, [0x66, 0x0F, 0x38, 0x38, 0xC1]),
    (@ir.VecMaxS, @ir.I32x4, [0x66, 0x0F, 0x38, 0x3D, 0xC1]),
    (@ir.VecMinU, @ir.I16x8, [0x66, 0x0F, 0x38, 0x3A, 0xC1]),
    (@ir.VecMaxU, @ir.I32x4, [0x66, 0x0F, 0x38, 0x3F, 0xC1]),
  ]
  for entry in cases {
    let m = x86_vector_binary_module(entry.0, entry.1)
    let vr = @verify.validate_module(m)
    if !vr.通过 {
      abort(vr.诊断列表[0].message)
    }
    let compiled = compile_module(m)
    assert_true(x86_has_bytes(compiled.code, entry.2))
  }
  // I8x16 乘法按 16 位通道拆分：校验掩码广播与低位通道相乘指令。
  let byte_mul = compile_module(x86_vector_binary_module(@ir.VecMul, @ir.I8x16))
  assert_true(x86_has_bytes(byte_mul.code, [0x66, 0x0F, 0x70, 0xF6, 0x44]))
  assert_true(x86_has_bytes(byte_mul.code, [0x66, 0x0F, 0xD5, 0xD3]))
  // I64x2 有符号/无符号极值：pcmpgtq 掩码、64 位符号翻转掩码与高位掩码寄存器。
  let i64_min = compile_module(x86_vector_binary_module(@ir.VecMinS, @ir.I64x2))
  assert_true(x86_has_bytes(i64_min.code, [0x66, 0x44, 0x0F, 0x6F, 0xFA]))
  let i64_maxu = compile_module(x86_vector_binary_module(@ir.VecMaxU, @ir.I64x2))
  assert_true(x86_has_bytes(i64_maxu.code, [0x66, 0x0F, 0x70, 0xD2, 0x44]))
  assert_true(x86_has_bytes(i64_maxu.code, [0x66, 0x0F, 0x38, 0x37, 0xEC]))
  // 浮点极值与伪极值：显式比较掩码与 NaN 自比较谓词。
  let min_f32 = compile_module(x86_vector_binary_module(@ir.VecMinF, @ir.F32x4))
  assert_true(x86_has_bytes(min_f32.code, [0x0F, 0xC2, 0xD9, 0x01]))
  assert_true(x86_has_bytes(min_f32.code, [0x0F, 0xC2, 0xD2, 0x04]))
}

test "x86_64 向量：一元、移位、比较与规约生成目标指令" {
  let b = @ir.new_func_builder("向量运算", "sunlot_向量运算", @ir.CInternal)
  let p = b.add_param("甲", @ir.TVector(@ir.I32x4))
  let pb = b.add_param("乙", @ir.TVector(@ir.I32x4))
  let a = b.new_value(@ir.TVector(@ir.I32x4))
  b.emit(@ir.instr_slot_read(a, p))
  let c = b.new_value(@ir.TVector(@ir.I32x4))
  b.emit(@ir.instr_slot_read(c, pb))
  let neg = b.new_value(@ir.TVector(@ir.I32x4))
  b.emit(@ir.instr_vector_unary(@ir.VecNeg, neg, a, @ir.I32x4))
  let abs = b.new_value(@ir.TVector(@ir.I32x4))
  b.emit(@ir.instr_vector_unary(@ir.VecAbs, abs, a, @ir.I32x4))
  let inv = b.new_value(@ir.TVector(@ir.I32x4))
  b.emit(@ir.instr_vector_unary(@ir.VecNot, inv, a, @ir.I32x4))
  let shl0 = b.new_value(@ir.TVector(@ir.I32x4))
  b.emit(@ir.instr_vector_shift(@ir.VecShl, shl0, a, 0, @ir.I32x4))
  let shl = b.new_value(@ir.TVector(@ir.I32x4))
  b.emit(@ir.instr_vector_shift(@ir.VecShl, shl, a, 7, @ir.I32x4))
  let shru = b.new_value(@ir.TVector(@ir.I32x4))
  b.emit(@ir.instr_vector_shift(@ir.VecShrU, shru, a, 31, @ir.I32x4))
  let cmpq = b.new_value(@ir.TVector(@ir.I32x4))
  b.emit(@ir.instr_vector_compare(@ir.VecGtS, cmpq, a, c, @ir.I32x4))
  let cmpeq = b.new_value(@ir.TVector(@ir.I32x4))
  b.emit(@ir.instr_vector_compare(@ir.VecEq, cmpeq, a, c, @ir.I32x4))
  let any = b.new_value(@ir.TBool)
  b.emit(@ir.instr_vector_reduce(@ir.VecAnyTrue, any, a, @ir.I32x4))
  let all = b.new_value(@ir.TBool)
  b.emit(@ir.instr_vector_reduce(@ir.VecAllTrue, all, a, @ir.I32x4))
  let mask = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_vector_reduce(@ir.VecBitmask, mask, a, @ir.I32x4))
  let comb = b.new_value(@ir.TBool)
  b.emit(@ir.instr_bool_bin(@ir.BoolAnd, comb, any, all))
  b.set_return_type(@ir.ty_i32())
  b.emit(@ir.instr_return(mask))
  let m = @ir.new_module("向量运算")
  ignore(m.add_function(b.finish()))
  let module = m.with_entry(0)
  let vr = @verify.validate_module(module)
  if !vr.通过 {
    abort(vr.诊断列表[0].message)
  }
  let compiled = compile_module(module)
  // pabsd、pslld #7、psrld #31、pcmpgtd、pcmpeqd、movmskps。
  assert_true(x86_has_bytes(compiled.code, [0x66, 0x0F, 0x38, 0x1E, 0xC0]))
  assert_true(x86_has_bytes(compiled.code, [0x66, 0x0F, 0x72, 0xF0, 0x07]))
  assert_true(x86_has_bytes(compiled.code, [0x66, 0x0F, 0x72, 0xD0, 0x1F]))
  assert_true(x86_has_bytes(compiled.code, [0x66, 0x0F, 0x66, 0xC1]))
  assert_true(x86_has_bytes(compiled.code, [0x66, 0x0F, 0x76, 0xC1]))
  assert_true(x86_has_bytes(compiled.code, [0x0F, 0x50, 0xC0]))
  assert_true(compiled.code.length() > 0)

  let fb = @ir.new_func_builder("浮点向量比较", "sunlot_浮点向量比较", @ir.CInternal)
  let pf = fb.add_param("甲", @ir.TVector(@ir.F64x2))
  let pg = fb.add_param("乙", @ir.TVector(@ir.F64x2))
  let fa = fb.new_value(@ir.TVector(@ir.F64x2))
  fb.emit(@ir.instr_slot_read(fa, pf))
  let fc = fb.new_value(@ir.TVector(@ir.F64x2))
  fb.emit(@ir.instr_slot_read(fc, pg))
  let feq = fb.new_value(@ir.TVector(@ir.F64x2))
  fb.emit(@ir.instr_vector_compare(@ir.VecEq, feq, fa, fc, @ir.F64x2))
  let fne = fb.new_value(@ir.TVector(@ir.F64x2))
  fb.emit(@ir.instr_vector_compare(@ir.VecNe, fne, fa, fc, @ir.F64x2))
  let fle = fb.new_value(@ir.TVector(@ir.F64x2))
  fb.emit(@ir.instr_vector_compare(@ir.VecLe, fle, fa, fc, @ir.F64x2))
  fb.set_return_type(@ir.TVector(@ir.F64x2))
  fb.emit(@ir.instr_return(fle))
  let fm = @ir.new_module("浮点向量比较")
  ignore(fm.add_function(fb.finish()))
  let fmodule = fm.with_entry(0)
  let fvr = @verify.validate_module(fmodule)
  if !fvr.通过 {
    abort(fvr.诊断列表[0].message)
  }
  let fcompiled = compile_module(fmodule)
  // cmppd xmm0, xmm1：谓词 0 相等、4 无序不等、2 小于等于。
  assert_true(x86_has_bytes(fcompiled.code, [0x66, 0x0F, 0xC2, 0xC1, 0x00]))
  assert_true(x86_has_bytes(fcompiled.code, [0x66, 0x0F, 0xC2, 0xC1, 0x04]))
  assert_true(x86_has_bytes(fcompiled.code, [0x66, 0x0F, 0xC2, 0xC1, 0x02]))
}

test "x86_64 向量：64 位整数乘、移位与规约及字节通道移位生成关键指令" {
  let b = @ir.new_func_builder("64位向量运算", "sunlot_64位向量运算", @ir.CInternal)
  let p = b.add_param("甲", @ir.TVector(@ir.I64x2))
  let q = b.add_param("乙", @ir.TVector(@ir.I64x2))
  let a = b.new_value(@ir.TVector(@ir.I64x2))
  b.emit(@ir.instr_slot_read(a, p))
  let c = b.new_value(@ir.TVector(@ir.I64x2))
  b.emit(@ir.instr_slot_read(c, q))
  let mul = b.new_value(@ir.TVector(@ir.I64x2))
  b.emit(@ir.instr_vector_binary(@ir.VecMul, mul, a, c, @ir.I64x2))
  let shrs = b.new_value(@ir.TVector(@ir.I64x2))
  b.emit(@ir.instr_vector_shift(@ir.VecShrS, shrs, mul, 5, @ir.I64x2))
  let shl = b.new_value(@ir.TVector(@ir.I64x2))
  b.emit(@ir.instr_vector_shift(@ir.VecShl, shl, mul, 9, @ir.I64x2))
  let mask = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_vector_reduce(@ir.VecBitmask, mask, shl, @ir.I64x2))
  let any = b.new_value(@ir.TBool)
  b.emit(@ir.instr_vector_reduce(@ir.VecAnyTrue, any, shrs, @ir.I64x2))
  b.set_return_type(@ir.ty_i32())
  b.emit(@ir.instr_return(mask))
  let m = @ir.new_module("64位向量运算")
  ignore(m.add_function(b.finish()))
  let module = m.with_entry(0)
  let vr = @verify.validate_module(module)
  if !vr.通过 {
    abort(vr.诊断列表[0].message)
  }
  let compiled = compile_module(module)
  // psllq #9 = 66 0f 73 f0 09；movmskpd eax,xmm0 = 66 0f 50 c0；sar rax,#5 = 48 c1 f8 05。
  assert_true(x86_has_bytes(compiled.code, [0x66, 0x0F, 0x73, 0xF0, 0x09]))
  assert_true(x86_has_bytes(compiled.code, [0x66, 0x0F, 0x50, 0xC0]))
  assert_true(x86_has_bytes(compiled.code, [0x48, 0xC1, 0xF8, 0x05]))
  // 64 位无符号比较：符号位翻转掩码为两通道 0x8000000000000000 广播。
  let ub = @ir.new_func_builder("无符号比较", "sunlot_无符号比较", @ir.CInternal)
  let up = ub.add_param("甲", @ir.TVector(@ir.I64x2))
  let uq = ub.add_param("乙", @ir.TVector(@ir.I64x2))
  let ua = ub.new_value(@ir.TVector(@ir.I64x2))
  ub.emit(@ir.instr_slot_read(ua, up))
  let uc = ub.new_value(@ir.TVector(@ir.I64x2))
  ub.emit(@ir.instr_slot_read(uc, uq))
  let ucmp = ub.new_value(@ir.TVector(@ir.I64x2))
  ub.emit(@ir.instr_vector_compare(@ir.VecLtU, ucmp, ua, uc, @ir.I64x2))
  ub.set_return_type(@ir.TVector(@ir.I64x2))
  ub.emit(@ir.instr_return(ucmp))
  let um = @ir.new_module("64位无符号比较")
  ignore(um.add_function(ub.finish()))
  let ucompiled = compile_module(um.with_entry(0))
  assert_true(x86_has_bytes(ucompiled.code, [0x66, 0x0F, 0x70, 0xD2, 0x44]))
  assert_true(x86_has_bytes(ucompiled.code, [0x66, 0x0F, 0x38, 0x37, 0xC8]))

  // 浮点位非按位取反，不区分浮点形状。
  let nb = @ir.new_func_builder("浮点位非", "sunlot_浮点位非", @ir.CInternal)
  let np = nb.add_param("甲", @ir.TVector(@ir.F32x4))
  let na = nb.new_value(@ir.TVector(@ir.F32x4))
  nb.emit(@ir.instr_slot_read(na, np))
  let nr = nb.new_value(@ir.TVector(@ir.F32x4))
  nb.emit(@ir.instr_vector_unary(@ir.VecNot, nr, na, @ir.F32x4))
  nb.set_return_type(@ir.TVector(@ir.F32x4))
  nb.emit(@ir.instr_return(nr))
  let nm = @ir.new_module("浮点位非")
  ignore(nm.add_function(nb.finish()))
  let ncompiled = compile_module(nm.with_entry(0))
  assert_true(x86_has_bytes(ncompiled.code, [0x66, 0x0F, 0x76, 0xD2]))
  assert_true(x86_has_bytes(ncompiled.code, [0x66, 0x0F, 0xEF, 0xC2]))

  // 位型规约按 16 个字节通道解释：全真用 pcmpeqb 与 pmovmskb，位掩码取 pmovmskb 符号位。
  let rb = @ir.new_func_builder("位型规约", "sunlot_位型规约", @ir.CInternal)
  let rp = rb.add_param("甲", @ir.TVector(@ir.V128Bits))
  let ra = rb.new_value(@ir.TVector(@ir.V128Bits))
  rb.emit(@ir.instr_slot_read(ra, rp))
  let rall = rb.new_value(@ir.TBool)
  rb.emit(@ir.instr_vector_reduce(@ir.VecAllTrue, rall, ra, @ir.V128Bits))
  let rmask = rb.new_value(@ir.ty_i32())
  rb.emit(@ir.instr_vector_reduce(@ir.VecBitmask, rmask, ra, @ir.V128Bits))
  rb.set_return_type(@ir.ty_i32())
  rb.emit(@ir.instr_return(rmask))
  let rm = @ir.new_module("位型规约")
  ignore(rm.add_function(rb.finish()))
  let rmodule = rm.with_entry(0)
  let rvr = @verify.validate_module(rmodule)
  if !rvr.通过 {
    abort(rvr.诊断列表[0].message)
  }
  let rcompiled = compile_module(rmodule)
  assert_true(x86_has_bytes(rcompiled.code, [0x66, 0x0F, 0xEF, 0xC9]))
  assert_true(x86_has_bytes(rcompiled.code, [0x66, 0x0F, 0x74, 0xC1]))
  assert_true(x86_has_bytes(rcompiled.code, [0x66, 0x0F, 0xD7, 0xC0]))
  assert_true(x86_has_bytes(rcompiled.code, [0x48, 0x63, 0xC0]))

  let sb = @ir.new_func_builder("字节移位", "sunlot_字节移位", @ir.CInternal)
  let sp = sb.add_param("甲", @ir.TVector(@ir.I8x16))
  let sv = sb.new_value(@ir.TVector(@ir.I8x16))
  sb.emit(@ir.instr_slot_read(sv, sp))
  let sr = sb.new_value(@ir.TVector(@ir.I8x16))
  sb.emit(@ir.instr_vector_shift(@ir.VecShrU, sr, sv, 3, @ir.I8x16))
  sb.set_return_type(@ir.TVector(@ir.I8x16))
  sb.emit(@ir.instr_return(sr))
  let sm = @ir.new_module("字节移位")
  ignore(sm.add_function(sb.finish()))
  let scompiled = compile_module(sm.with_entry(0))
  // shr rax,cl（字节通道循环中动态移位）= 48 d3 e8。
  assert_true(x86_has_bytes(scompiled.code, [0x48, 0xD3, 0xE8]))
}

test "x86_64 向量：通道提取与替换按通道宽度读写并生成目标指令" {
  let b = @ir.new_func_builder("通道提取替换", "sunlot_通道提取替换", @ir.CInternal)
  b.set_return_type(@ir.ty_i32())
  let p = b.add_param("向量", @ir.TVector(@ir.I32x4))
  let a = b.new_value(@ir.TVector(@ir.I32x4))
  b.emit(@ir.instr_slot_read(a, p))
  let x = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_vector_extract_lane(x, a, @ir.I32x4, 2, true))
  let one = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_const_int(one, 7L))
  let replaced = b.new_value(@ir.TVector(@ir.I32x4))
  b.emit(@ir.instr_vector_replace_lane(replaced, a, one, @ir.I32x4, 1))
  let y = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_vector_extract_lane(y, replaced, @ir.I32x4, 1, true))
  let sum = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_int_bin(@ir.IntAdd, sum, x, y))
  b.emit(@ir.instr_return(sum))
  let m = @ir.new_module("通道提取替换")
  ignore(m.add_function(b.finish()))
  let module = m.with_entry(0)
  let vr = @verify.validate_module(module)
  if !vr.通过 {
    abort(vr.诊断列表[0].message)
  }
  let compiled = compile_module(module)
  // 提取：movsxd rax, [rbp + disp]（48 63 85 ...）；替换：movdqu 16 字节读写与 32 位通道写入。
  assert_true(x86_has_bytes(compiled.code, [0xF3, 0x0F, 0x6F]))
  assert_true(x86_has_bytes(compiled.code, [0xF3, 0x0F, 0x7F]))
  assert_true(x86_has_bytes(compiled.code, [0x48, 0x63, 0x85]))
  assert_true(x86_has_bytes(compiled.code, [0x40, 0x89, 0x85]))
  // 有符号 32 位提取按 W32 符号扩展到 64 位；替换通道按 32 位写回结果槽。
  let mut found_i32_extract = false
  let mut found_i32_replace = false
  for i in 0..=(compiled.code.length() - 7) {
    if compiled.code[i].to_int() == 0x48 && compiled.code[i + 1].to_int() == 0x63 &&
      compiled.code[i + 2].to_int() == 0x85 {
      found_i32_extract = true
    }
    if compiled.code[i].to_int() == 0x40 && compiled.code[i + 1].to_int() == 0x89 &&
      compiled.code[i + 2].to_int() == 0x85 {
      found_i32_replace = true
    }
  }
  assert_true(found_i32_extract)
  assert_true(found_i32_replace)

  for entry in [
    (@ir.I8x16, @ir.TInt(@ir.I8, @ir.Signed), 1),
    (@ir.I64x2, @ir.ty_i64(), 1),
    (@ir.F32x4, @ir.TFloat(@ir.F32), 1),
    (@ir.F64x2, @ir.TFloat(@ir.F64), 1),
  ] {
    let shape = entry.0
    let scalar_ty = entry.1
    let lane = entry.2
    let fb = @ir.new_func_builder("通道形状", "sunlot_通道形状", @ir.CInternal)
    fb.set_return_type(@ir.TVector(shape))
    let fp = fb.add_param("向量", @ir.TVector(shape))
    let fv = fb.new_value(@ir.TVector(shape))
    fb.emit(@ir.instr_slot_read(fv, fp))
    let scalar = fb.new_value(scalar_ty)
    if scalar_ty is @ir.TFloat(_) {
      fb.emit(@ir.instr_const_float(scalar, 1.5))
    } else {
      fb.emit(@ir.instr_const_int(scalar, 7L))
    }
    let replaced = fb.new_value(@ir.TVector(shape))
    fb.emit(@ir.instr_vector_replace_lane(replaced, fv, scalar, shape, lane))
    fb.emit(@ir.instr_return(replaced))
    let fm = @ir.new_module("通道形状")
    ignore(fm.add_function(fb.finish()))
    let fmodule = fm.with_entry(0)
    let fvr = @verify.validate_module(fmodule)
    if !fvr.通过 {
      abort(fvr.诊断列表[0].message)
    }
    let fcompiled = compile_module(fmodule)
    assert_true(x86_has_bytes(fcompiled.code, [0xF3, 0x0F, 0x7F]))
  }
}

test "x86_64 向量：内存装载与存储使用 movdqu 访问地址" {
  let b = @ir.new_func_builder("向量内存", "sunlot_向量内存", @ir.CInternal)
  b.set_return_type(@ir.TVector(@ir.I32x4))
  let p_slot = b.add_param("地址", @ir.TRawPtr)
  let p = b.new_value(@ir.TRawPtr)
  b.emit(@ir.instr_slot_read(p, p_slot))
  let v = b.new_value(@ir.TVector(@ir.I32x4))
  b.emit(@ir.instr_vector_load(v, p, @ir.I32x4))
  b.emit(@ir.instr_vector_store(p, v, @ir.I32x4))
  b.emit(@ir.instr_return(v))
  let m = @ir.new_module("向量内存")
  ignore(m.add_function(b.finish()))
  let module = m.with_entry(0)
  let vr = @verify.validate_module(module)
  if !vr.通过 {
    abort(vr.诊断列表[0].message)
  }
  let compiled = compile_module(module)
  // movdqu xmm0, [rax+0] = f3 0f 6f 80 00 00 00 00；movdqu [rdx+0], xmm0 = f3 0f 7f 82 00 00 00 00。
  assert_true(x86_has_bytes(compiled.code, [0xF3, 0x0F, 0x6F, 0x80, 0x00, 0x00, 0x00, 0x00]))
  assert_true(x86_has_bytes(compiled.code, [0xF3, 0x0F, 0x7F, 0x82, 0x00, 0x00, 0x00, 0x00]))
}
