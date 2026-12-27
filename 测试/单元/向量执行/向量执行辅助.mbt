///|
/// 向量指令端到端执行辅助：构造带可写数据缓冲的 IR 模块，在 PE 中通过条件分支
/// 检查结果并返回首个失败编号；全部通过返回 0。Windows 宿主机运行 PE 验证
/// 真实机器码语义，其余宿主仅做编译与校验。

pub fn vec_exec_externals() -> Array[@ir.ExternDecl] {
  [{
    name: "ExitProcess",
    library: "kernel32.dll",
    symbol: "ExitProcess",
    params: [@ir.ty_i32()],
    ret_ty: @ir.TUnit,
    conv: @ir.CExternal,
    is_syscall: false,
  }]
}

pub fn vec_new_module_with_buffers(b : @ir.FuncBuilder, name : String) -> @ir.Module {
  let m = @ir.new_module(name)
  ignore(
    m.add_global({
      name: "缓冲",
      ty: @ir.TVector(@ir.V128Bits),
      mutable: true,
      root: false,
      has_init: true,
      init_int: 0x1122334455667788L,
      line: 1,
      col: 1,
    }),
  )
  for i in 0..<4 {
    ignore(
      m.add_global({
        name: "填充" + i.to_string(),
        ty: @ir.ty_i64(),
        mutable: true,
        root: false,
        has_init: true,
        init_int: 0x5A5A5A5A5A5A5A5AL,
        line: 1,
        col: 1,
      }),
    )
  }
  ignore(m.add_function(b.finish()))
  m.with_externals(vec_exec_externals()).with_entry(0)
}

pub fn vec_const_i32(b : @ir.FuncBuilder, value : Int64) -> @ir.ValueId {
  let v = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_const_int(v, value))
  v
}

pub fn vec_const_i64(b : @ir.FuncBuilder, value : Int64) -> @ir.ValueId {
  let v = b.new_value(@ir.ty_i64())
  b.emit(@ir.instr_const_int(v, value))
  v
}

pub fn vec_const_float(b : @ir.FuncBuilder, ty : @ir.Ty, value : Double) -> @ir.ValueId {
  let v = b.new_value(ty)
  b.emit(@ir.instr_const_float(v, value))
  v
}

pub fn vec_buffer_addr(b : @ir.FuncBuilder) -> @ir.ValueId {
  let addr = b.new_value(@ir.TRawPtr)
  b.emit(@ir.instr_global_addr(addr, @ir.GlobalId::from_int(0)))
  addr
}

pub fn vec_expect_i64(
  b : @ir.FuncBuilder,
  actual : @ir.ValueId,
  expected : Int64,
  code : Int,
) -> Unit {
  let expected_v = vec_const_i64(b, expected)
  let cond = b.new_value(@ir.TBool)
  b.emit(@ir.instr_int_cmp(@ir.PEqual, cond, actual, expected_v))
  let pass = b.add_block(b.fresh_label("检查过"))
  let fail = b.add_block(b.fresh_label("检查错"))
  b.emit(@ir.instr_cond_jump(cond, pass, [], fail, []))
  b.set_block(fail)
  let fail_code = vec_const_i32(b, code.to_int64())
  b.emit(@ir.instr_return(fail_code))
  b.set_block(pass)
}

pub fn vec_expect_int(
  b : @ir.FuncBuilder,
  actual : @ir.ValueId,
  expected : Int64,
  code : Int,
) -> Unit {
  let wide = b.new_value(@ir.ty_i64())
  b.emit(@ir.instr_convert(@ir.IntCast, wide, actual))
  vec_expect_i64(b, wide, expected, code)
}

pub fn vec_expect_bool(
  b : @ir.FuncBuilder,
  actual : @ir.ValueId,
  expected : Bool,
  code : Int,
) -> Unit {
  let pass = b.add_block(b.fresh_label("检查过"))
  let fail = b.add_block(b.fresh_label("检查错"))
  if expected {
    b.emit(@ir.instr_cond_jump(actual, pass, [], fail, []))
  } else {
    b.emit(@ir.instr_cond_jump(actual, fail, [], pass, []))
  }
  b.set_block(fail)
  let fail_code = vec_const_i32(b, code.to_int64())
  b.emit(@ir.instr_return(fail_code))
  b.set_block(pass)
}

pub fn vec_expect_bits(
  b : @ir.FuncBuilder,
  shape : @ir.VecShape,
  vector : @ir.ValueId,
  expected_low : UInt64,
  expected_high : UInt64,
  code : Int,
) -> Unit {
  let addr = vec_buffer_addr(b)
  b.emit(@ir.instr_vector_store(addr, vector, shape))
  let low = b.new_value(@ir.ty_i64())
  b.emit(@ir.instr_mem_load(low, addr, @ir.W64, true))
  vec_expect_i64(b, low, expected_low.reinterpret_as_int64(), code)
  let eight = vec_const_i64(b, 8L)
  let addr8 = b.new_value(@ir.TRawPtr)
  b.emit(@ir.instr_ptr_offset(addr8, addr, eight))
  let high = b.new_value(@ir.ty_i64())
  b.emit(@ir.instr_mem_load(high, addr8, @ir.W64, true))
  vec_expect_i64(b, high, expected_high.reinterpret_as_int64(), code)
}

pub fn vec_expect_memory_byte(
  b : @ir.FuncBuilder,
  addr : @ir.ValueId,
  offset : Int64,
  expected : Int64,
  code : Int,
) -> Unit {
  let off = vec_const_i64(b, offset)
  let p = b.new_value(@ir.TRawPtr)
  b.emit(@ir.instr_ptr_offset(p, addr, off))
  let byte = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_mem_load(byte, p, @ir.W8, false))
  vec_expect_int(b, byte, expected, code)
}

pub fn vec_int_lane_ty(shape : @ir.VecShape) -> @ir.Ty {
  match shape {
    @ir.I8x16 => @ir.TInt(@ir.I8, @ir.Signed)
    @ir.I16x8 => @ir.TInt(@ir.I16, @ir.Signed)
    @ir.I32x4 => @ir.TInt(@ir.I32, @ir.Signed)
    @ir.I64x2 => @ir.TInt(@ir.I64, @ir.Signed)
    _ => abort("向量测试：非法整数形状。")
  }
}

pub fn vec_build_int(
  b : @ir.FuncBuilder,
  shape : @ir.VecShape,
  lanes : Array[Int64],
) -> @ir.ValueId {
  let lane_ty = vec_int_lane_ty(shape)
  let first = b.new_value(lane_ty)
  b.emit(@ir.instr_const_int(first, lanes[0]))
  let mut current = b.new_value(@ir.TVector(shape))
  b.emit(@ir.instr_vector_splat(current, first, shape))
  for i in 1..<lanes.length() {
    let scalar = b.new_value(lane_ty)
    b.emit(@ir.instr_const_int(scalar, lanes[i]))
    let next = b.new_value(@ir.TVector(shape))
    b.emit(@ir.instr_vector_replace_lane(next, current, scalar, shape, i))
    current = next
  }
  current
}

pub fn vec_build_f32x4(b : @ir.FuncBuilder, lanes : Array[Double]) -> @ir.ValueId {
  let lane_ty = @ir.TFloat(@ir.F32)
  let first = vec_const_float(b, lane_ty, lanes[0])
  let mut current = b.new_value(@ir.TVector(@ir.F32x4))
  b.emit(@ir.instr_vector_splat(current, first, @ir.F32x4))
  for i in 1..<lanes.length() {
    let scalar = vec_const_float(b, lane_ty, lanes[i])
    let next = b.new_value(@ir.TVector(@ir.F32x4))
    b.emit(@ir.instr_vector_replace_lane(next, current, scalar, @ir.F32x4, i))
    current = next
  }
  current
}

pub fn vec_build_f64x2(b : @ir.FuncBuilder, lanes : Array[Double]) -> @ir.ValueId {
  let lane_ty = @ir.TFloat(@ir.F64)
  let first = vec_const_float(b, lane_ty, lanes[0])
  let mut current = b.new_value(@ir.TVector(@ir.F64x2))
  b.emit(@ir.instr_vector_splat(current, first, @ir.F64x2))
  for i in 1..<lanes.length() {
    let scalar = vec_const_float(b, lane_ty, lanes[i])
    let next = b.new_value(@ir.TVector(@ir.F64x2))
    b.emit(@ir.instr_vector_replace_lane(next, current, scalar, @ir.F64x2, i))
    current = next
  }
  current
}

pub fn vec_pack_u64_lanes(vals : Array[UInt64], bits : Int) -> (UInt64, UInt64) {
  let per = 64 / bits
  let mask : UInt64 = if bits == 64 {
    0xFFFFFFFFFFFFFFFFUL
  } else if bits == 32 {
    0xFFFFFFFFUL
  } else if bits == 16 {
    0xFFFFUL
  } else {
    0xFFUL
  }
  let mut low = 0UL
  let mut high = 0UL
  for i in 0..<vals.length() {
    let placed = (vals[i] & mask) << ((i % per) * bits)
    if i < per {
      low = low | placed
    } else {
      high = high | placed
    }
  }
  (low, high)
}

pub fn vec_pack_int_lanes(vals : Array[Int64], bits : Int) -> (UInt64, UInt64) {
  let unsigned : Array[UInt64] = []
  for value in vals {
    unsigned.push(value.reinterpret_as_uint64())
  }
  vec_pack_u64_lanes(unsigned, bits)
}

pub fn vec_f32_bits(value : Double) -> UInt64 {
  Float::from_double(value).reinterpret_as_uint().to_uint64()
}

pub fn vec_f64_bits(value : Double) -> UInt64 {
  value.reinterpret_as_uint64()
}

pub fn vec_f32_lane_bits(lanes : Array[Double]) -> Array[UInt64] {
  let bits : Array[UInt64] = []
  for lane in lanes {
    bits.push(vec_f32_bits(lane))
  }
  bits
}

pub fn vec_f64_lane_bits(lanes : Array[Double]) -> Array[UInt64] {
  let bits : Array[UInt64] = []
  for lane in lanes {
    bits.push(vec_f64_bits(lane))
  }
  bits
}

pub fn vec_expect_f32_bits(
  b : @ir.FuncBuilder,
  value : @ir.ValueId,
  expected : UInt64,
  code : Int,
) -> Unit {
  let bits = b.new_value(@ir.TInt(@ir.I32, @ir.Unsigned))
  b.emit(@ir.instr_convert(@ir.Bitcast, bits, value))
  vec_expect_int(b, bits, expected.reinterpret_as_int64(), code)
}

pub fn vec_expect_f64_bits(
  b : @ir.FuncBuilder,
  value : @ir.ValueId,
  expected : UInt64,
  code : Int,
) -> Unit {
  let bits = b.new_value(@ir.ty_u64())
  b.emit(@ir.instr_convert(@ir.Bitcast, bits, value))
  vec_expect_int(b, bits, expected.reinterpret_as_int64(), code)
}

pub fn vec_run_pe(m : @ir.Module, tag : String) -> Int {
  let vr = @verify.validate_module(m)
  if !vr.通过 {
    abort(vr.诊断列表[0].message)
  }
  let bytes = match @biface.编译到目标(m, @pub.Target::WindowsX86_64) {
    Ok(value) => value
    Err(diagnostics) => abort(diagnostics[0].message)
  }
  let path = "向量执行-" + tag + ".exe"
  @fs.write_bytes_to_file(path, Bytes::from_array(bytes)) catch {
    @fs.IOError(message) => abort("写入 PE 失败：" + message)
  }
  let code = @service.run_host_process(path, [])
  let _ = try @fs.remove_file(path) catch { _ => () }
  code
}
