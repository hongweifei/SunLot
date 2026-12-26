/// 向量广播位模式生成的单元测试（白盒）。

fn 包含字节序列(code : Array[Byte], pattern : Array[Int]) -> Bool {
  if pattern.length() == 0 || pattern.length() > code.length() {
    return false
  }
  for i in 0..=(code.length() - pattern.length()) {
    let mut same = true
    for j in 0..<pattern.length() {
      if code[i + j].to_int() != pattern[j] {
        same = false
      }
    }
    if same {
      return true
    }
  }
  false
}

fn 广播指令(shape : @ir.VecShape) -> Assembler {
  let asm = new_assembler()
  splat_bits_x86_64(asm, shape)
  asm
}

test "x86_64 向量广播：整数与单精度形状重复低位" {
  // 符号扩展后装载乘数并执行 imul rax, rcx。
  let i8 = 广播指令(@ir.I8x16)
  assert_true(i8.code.length() == 18)
  assert_true(
    包含字节序列(i8.code, [
      1, 1, 1, 1, 1, 1, 1, 1,
    ]),
  )
  let i16 = 广播指令(@ir.I16x8)
  assert_true(i16.code.length() == 18)
  assert_true(包含字节序列(i16.code, [1, 0, 1, 0, 1, 0, 1, 0]))
  for shape in [@ir.I32x4, @ir.F32x4] {
    let asm = 广播指令(shape)
    assert_true(asm.code.length() == 27)
    assert_true(
      包含字节序列(asm.code, [
        1, 0, 0, 0, 1, 0, 0, 0,
      ]),
    )
  }
}

test "x86_64 向量广播：64 位与双精度形状保持原位模式" {
  for shape in [@ir.V128Bits, @ir.I64x2, @ir.F64x2] {
    let asm = 广播指令(shape)
    assert_true(asm.code.length() == 0)
  }
}
