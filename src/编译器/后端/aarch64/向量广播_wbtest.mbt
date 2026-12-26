/// 向量广播位模式生成的单元测试（白盒）。

fn 指令字数(asm : Assembler) -> Array[Int] {
  let words : Array[Int] = []
  let mut offset = 0
  while offset + 4 <= asm.code.length() {
    let mut value = 0
    for i in 0..<4 {
      value = value | (asm.code[offset + i].to_int() << (8 * i))
    }
    words.push(value)
    offset = offset + 4
  }
  words
}

fn 广播指令(shape : @ir.VecShape) -> Assembler {
  let asm = new_assembler()
  splat_bits_aarch64(asm, shape)
  asm
}

fn 位模式等于(words : Array[Int], start : Int, value : UInt64) -> Bool {
  // 还原 movz/movk 四条指令拼出的 64 位立即数。
  let mut assembled : UInt64 = 0UL
  for i in 0..<4 {
    let word = words[start + i]
    let imm = ((word >> 5) & 0xFFFF).to_uint64()
    assembled = assembled | (imm << (16 * i))
  }
  assembled == value
}

test "AArch64 向量广播：整数与单精度形状重复低位" {
  for shape in [@ir.I8x16, @ir.I16x8, @ir.I32x4, @ir.F32x4] {
    let asm = 广播指令(shape)
    let words = 指令字数(asm)
    assert_true(words.length() == 6)
    // 扩展指令之后连续四条 movz/movk 拼出重复倍率。
    assert_true(位模式等于(words, 1, @gen.splat_multiplier(shape)))
    // 末条为 mul x9, x9, x10。
    assert_true(words[5] == 0x9B0A7D29)
  }
}

test "AArch64 向量广播：64 位与双精度形状保持原位模式" {
  for shape in [@ir.V128Bits, @ir.I64x2, @ir.F64x2] {
    let asm = 广播指令(shape)
    assert_true(asm.code.length() == 0)
  }
}
