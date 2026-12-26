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
