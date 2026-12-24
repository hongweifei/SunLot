/// 浮点比较谓词到条件码与结果合成的单元测试（白盒）。

/// 收集汇编器字节序列中所有 SETcc 的次操作码（0F 9x 的 x）。
fn 条件码集合(asm : Assembler) -> Array[Int] {
  let found : Array[Int] = []
  let mut index = 0
  while index + 1 < asm.code.length() {
    if asm.code[index].to_int() == 0x0F {
      let opcode = asm.code[index + 1].to_int()
      if opcode >= 0x90 && opcode <= 0x9F {
        found.push(opcode - 0x90)
      }
    }
    index = index + 1
  }
  found
}

test "浮点比较：谓词映射选择正确的 ucomisd/ucomiss 条件码" {
  // ucomisd/ucomiss 在任一侧为 NaN 时置 ZF=PF=CF=1（无序）。
  // 等于 4、不等于 5、低于 2、低于等于 6、高于 7、高于等于 3。
  assert_true(float_pred_cond(@ir.PEqual) is CEqual)
  assert_true(float_pred_cond(@ir.PNotEqual) is CNotEqual)
  assert_true(float_pred_cond(@ir.PLess) is CLessUnsigned)
  assert_true(float_pred_cond(@ir.PLessEqual) is CLessEqualUnsigned)
  assert_true(float_pred_cond(@ir.PGreater) is CGreaterUnsigned)
  assert_true(float_pred_cond(@ir.PGreaterEqual) is CGreaterEqualUnsigned)
  assert_true(cond_code(float_pred_cond(@ir.PEqual)) == 4)
  assert_true(cond_code(float_pred_cond(@ir.PNotEqual)) == 5)
  assert_true(cond_code(float_pred_cond(@ir.PLess)) == 2)
  assert_true(cond_code(float_pred_cond(@ir.PLessEqual)) == 6)
  assert_true(cond_code(float_pred_cond(@ir.PGreater)) == 7)
  assert_true(cond_code(float_pred_cond(@ir.PGreaterEqual)) == 3)
}

test "浮点比较：结果合成与无序（NaN）的处理" {
  // 等于、小于、小于等于：结论与 PF=0（有序）取合取，NaN 参与时为假。
  for pred in [@ir.PEqual, @ir.PLess, @ir.PLessEqual] {
    let asm = new_assembler()
    emit_float_cmp_result(asm, pred)
    let codes = 条件码集合(asm)
    assert_true(codes.length() == 2)
    assert_true(codes[0] == cond_code(float_pred_cond(pred)))
    assert_true(codes[1] == 0xB)
  }
  // 不等于：结论与 PF=1（无序）取或，NaN 与任何值都比较为真。
  let ne_asm = new_assembler()
  emit_float_cmp_result(ne_asm, @ir.PNotEqual)
  let ne_codes = 条件码集合(ne_asm)
  assert_true(ne_codes.length() == 2)
  assert_true(ne_codes[0] == 5)
  assert_true(ne_codes[1] == 0xA)
  // 大于、大于等于：无序时 CF=1 已使结论为假，无需再合取 PF。
  for pred in [@ir.PGreater, @ir.PGreaterEqual] {
    let asm = new_assembler()
    emit_float_cmp_result(asm, pred)
    let codes = 条件码集合(asm)
    assert_true(codes.length() == 1)
    assert_true(codes[0] == cond_code(float_pred_cond(pred)))
  }
}
