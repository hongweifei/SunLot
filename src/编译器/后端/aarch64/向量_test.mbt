/// 128 位向量机器码传递的 AArch64 后端测试。

test "AArch64 向量：传参与返回生成两半指令" {
  let b = @ir.new_func_builder("向量传参", "sunlot_向量传参", @ir.CInternal)
  b.set_return_type(@ir.TVector(@ir.V128Bits))
  let p = b.add_param("向量", @ir.TVector(@ir.V128Bits))
  let v = b.new_value(@ir.TVector(@ir.V128Bits))
  b.emit(@ir.instr_slot_read(v, p))
  b.emit(@ir.instr_return(v))
  let m = @ir.new_module("向量测试")
  ignore(m.add_function(b.finish()))
  let module = m.with_entry(0)
  let vr = @verify.validate_module(module)
  if !vr.通过 {
    abort(vr.诊断列表[0].message)
  }
  let compiled = compile_module(module)
  assert_true(compiled.code.length() > 0)
  assert_true(compiled.functions[0].frame_size >= 48)
}

test "AArch64 向量：块参数交换保持原值" {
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

test "AArch64 向量：条件跳转传递块参数" {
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
  let bp_else = b.add_block_param(else_block, @ir.TVector(@ir.V128Bits))
  b.emit(@ir.instr_cond_jump(cond, then_block, [vec], else_block, [vec]))
  b.set_block(then_block)
  b.emit(@ir.instr_return(bp))
  b.set_block(else_block)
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

test "AArch64 向量：全局变量读写十六字节" {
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

test "AArch64 向量：整数参数占满后向量使用栈单元" {
  let b = @ir.new_func_builder("向量溢出", "sunlot_向量溢出", @ir.CInternal)
  b.set_return_type(@ir.TVector(@ir.V128Bits))
  for i in 0..<10 {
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

test "AArch64 向量：调用返回两半写入结果槽" {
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


test "AArch64 向量：广播覆盖整数与浮点通道形状" {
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

/// 从编译结果中扫描小端 32 位指令字是否出现。
fn a64_has_word(code : Array[Byte], word : Int) -> Bool {
  if code.length() < 4 {
    return false
  }
  for i in 0..=(code.length() - 4) {
    if code[i].to_int() == (word & 0xFF) &&
      code[i + 1].to_int() == ((word >> 8) & 0xFF) &&
      code[i + 2].to_int() == ((word >> 16) & 0xFF) &&
      code[i + 3].to_int() == ((word >> 24) & 0xFF) {
      return true
    }
  }
  false
}

fn a64_vector_binary_module(
  op : @ir.VectorBinaryOp,
  shape : @ir.VecShape,
) -> @ir.Module raise {
  let lane_ty = match shape {
    @ir.I8x16 => @ir.TInt(@ir.I8, @ir.Signed)
    @ir.I16x8 => @ir.TInt(@ir.I16, @ir.Signed)
    @ir.I32x4 => @ir.ty_i32()
    @ir.I64x2 => @ir.ty_i64()
    @ir.F32x4 => @ir.TFloat(@ir.F32)
    @ir.F64x2 => @ir.ty_f64()
    @ir.V128Bits => @ir.ty_i64()
  }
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

test "AArch64 向量：二元运算族覆盖各形状并生成目标指令" {
  let cases : Array[(@ir.VectorBinaryOp, @ir.VecShape, Int)] = [
    (@ir.VecAnd, @ir.V128Bits, 0x4E211C02),
    (@ir.VecOr, @ir.I32x4, 0x4EA11C02),
    (@ir.VecXor, @ir.F64x2, 0x6E211C02),
    (@ir.VecAndNot, @ir.I8x16, 0x4E611C02),
    (@ir.VecAdd, @ir.I8x16, 0x4E218402),
    (@ir.VecSub, @ir.F32x4, 0x4EA1D402),
    (@ir.VecMul, @ir.I8x16, 0x4E219C02),
    (@ir.VecMul, @ir.I16x8, 0x4E619C02),
    (@ir.VecDiv, @ir.F64x2, 0x6E61FC02),
    (@ir.VecMinS, @ir.I32x4, 0x4EA16C02),
    (@ir.VecMaxU, @ir.I16x8, 0x6E616402),
    (@ir.VecMinS, @ir.I64x2, 0x4EE13402),
    (@ir.VecMaxU, @ir.I64x2, 0x6EE13402),
    (@ir.VecMinU, @ir.I64x2, 0x6EE13402),
    (@ir.VecMaxS, @ir.I64x2, 0x4EE13402),
    (@ir.VecMinF, @ir.F32x4, 0x4E21E402),
    (@ir.VecMaxF, @ir.F64x2, 0x4E61E402),
    (@ir.VecPMinF, @ir.F32x4, 0x6EA1E402),
    (@ir.VecPMaxF, @ir.F64x2, 0x6EE0E422),
  ]
  for entry in cases {
    let m = a64_vector_binary_module(entry.0, entry.1)
    let vr = @verify.validate_module(m)
    if !vr.通过 {
      abort(vr.诊断列表[0].message)
    }
    let compiled = compile_module(m)
    assert_true(a64_has_word(compiled.code, entry.2))
  }
}

test "AArch64 向量：一元、移位、比较与规约生成目标指令" {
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
  // neg 4s、abs 4s、mvn、shl #7、ushr #31、cmgt 4s、cmeq 4s、umov 4s[3] 与 lsl。
  assert_true(a64_has_word(compiled.code, 0x6EA0B802))
  assert_true(a64_has_word(compiled.code, 0x4EA0B802))
  assert_true(a64_has_word(compiled.code, 0x6E205802))
  assert_true(a64_has_word(compiled.code, 0x6F210402))
  assert_true(a64_has_word(compiled.code, 0x4EA13402))
  assert_true(a64_has_word(compiled.code, 0x6EA18C02))
  assert_true(a64_has_word(compiled.code, 0x0E1C3C0A))
  assert_true(compiled.code.length() > 0)
}

test "AArch64 向量：新增边界运算生成选通、64 位比较与位型规约指令" {
  let cmin = compile_module(
    a64_vector_binary_module(@ir.VecMinS, @ir.I64x2),
  )
  // cmgt v2.2d,v0.2d,v1.2d 与 bsl v2.16b,v1.16b,v0.16b。
  assert_true(a64_has_word(cmin.code, 0x4EE13402))
  assert_true(a64_has_word(cmin.code, 0x6E601C22))
  let cmaxu = compile_module(
    a64_vector_binary_module(@ir.VecMaxU, @ir.I64x2),
  )
  // cmhi v2.2d,v0.2d,v1.2d 与 bsl v2.16b,v0.16b,v1.16b。
  assert_true(a64_has_word(cmaxu.code, 0x6EE13402))
  assert_true(a64_has_word(cmaxu.code, 0x6E611C02))
  let cpmax = compile_module(
    a64_vector_binary_module(@ir.VecPMaxF, @ir.F64x2),
  )
  assert_true(a64_has_word(cpmax.code, 0x6EE0E422))
  assert_true(a64_has_word(cpmax.code, 0x6E601C22))

  let cb = @ir.new_func_builder("新增向量运算", "sunlot_新增向量运算", @ir.CInternal)
  let p = cb.add_param("甲", @ir.TVector(@ir.I64x2))
  let q = cb.add_param("乙", @ir.TVector(@ir.I64x2))
  let a = cb.new_value(@ir.TVector(@ir.I64x2))
  cb.emit(@ir.instr_slot_read(a, p))
  let c = cb.new_value(@ir.TVector(@ir.I64x2))
  cb.emit(@ir.instr_slot_read(c, q))
  let lt = cb.new_value(@ir.TVector(@ir.I64x2))
  cb.emit(@ir.instr_vector_compare(@ir.VecLtU, lt, a, c, @ir.I64x2))
  let ge = cb.new_value(@ir.TVector(@ir.I64x2))
  cb.emit(@ir.instr_vector_compare(@ir.VecGeU, ge, a, c, @ir.I64x2))
  let nf = cb.new_value(@ir.TVector(@ir.F64x2))
  let fp = cb.add_param("浮点", @ir.TVector(@ir.F64x2))
  let fv = cb.new_value(@ir.TVector(@ir.F64x2))
  cb.emit(@ir.instr_slot_read(fv, fp))
  cb.emit(@ir.instr_vector_unary(@ir.VecNot, nf, fv, @ir.F64x2))
  cb.set_return_type(@ir.TVector(@ir.F64x2))
  cb.emit(@ir.instr_return(nf))
  let cm = @ir.new_module("新增向量运算")
  ignore(cm.add_function(cb.finish()))
  let cmodule = cm.with_entry(0)
  let cvr = @verify.validate_module(cmodule)
  if !cvr.通过 {
    abort(cvr.诊断列表[0].message)
  }
  let ccompiled = compile_module(cmodule)
  // cmhi v2.2d,v1.2d,v0.2d 与 cmhs v2.2d,v0.2d,v1.2d；浮点位非复用 mvn。
  assert_true(a64_has_word(ccompiled.code, 0x6EE03422))
  assert_true(a64_has_word(ccompiled.code, 0x6EE13C02))
  assert_true(a64_has_word(ccompiled.code, 0x6E205802))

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
  rb_module_check(rm)
  let rcompiled = compile_module(rm.with_entry(0))
  // 第 16 个字节通道 umov w10, v0.b[15] = 0x0E1F3C0A。
  assert_true(a64_has_word(rcompiled.code, 0x0E1F3C0A))
}

test "AArch64 向量：通道提取与替换生成逐通道读写指令" {
  let b = @ir.new_func_builder("通道提取替换", "sunlot_通道提取替换", @ir.CInternal)
  b.set_return_type(@ir.TVector(@ir.I16x8))
  let p = b.add_param("向量", @ir.TVector(@ir.I16x8))
  let a = b.new_value(@ir.TVector(@ir.I16x8))
  b.emit(@ir.instr_slot_read(a, p))
  let x = b.new_value(@ir.TInt(@ir.I16, @ir.Signed))
  b.emit(@ir.instr_vector_extract_lane(x, a, @ir.I16x8, 3, true))
  let scalar = b.new_value(@ir.TInt(@ir.I16, @ir.Signed))
  b.emit(@ir.instr_const_int(scalar, 7L))
  let replaced = b.new_value(@ir.TVector(@ir.I16x8))
  b.emit(@ir.instr_vector_replace_lane(replaced, a, scalar, @ir.I16x8, 5))
  b.emit(@ir.instr_return(replaced))
  let m = @ir.new_module("通道提取替换")
  ignore(m.add_function(b.finish()))
  let module = m.with_entry(0)
  let vr = @verify.validate_module(module)
  if !vr.通过 {
    abort(vr.诊断列表[0].message)
  }
  let compiled = compile_module(module)
  // ldr q0, [x16]；umov w9, v0.h[3] = 0x0E0E3C09；通道替换写出保持其余通道并写第 5 通道。
  assert_true(a64_has_word(compiled.code, 0x3DC00200))
  assert_true(a64_has_word(compiled.code, 0x0E0E3C09))
  assert_true(a64_has_word(compiled.code, 0x3D800200))
  // strh w9, [x16]：16 位通道替换写入低 16 位。
  assert_true(a64_has_word(compiled.code, 0x78000209))
}

test "AArch64 向量：内存装载与存储使用 ldr/str q 访问地址" {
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
  // ldr q0, [x9] = 0x3DC00120；str q0, [x9] = 0x3D800120。
  assert_true(a64_has_word(compiled.code, 0x3DC00120))
  assert_true(a64_has_word(compiled.code, 0x3D800120))
}

fn rb_module_check(m : @ir.Module) -> Unit raise {
  let vr = @verify.validate_module(m)
  if !vr.通过 {
    abort(vr.诊断列表[0].message)
  }
}
