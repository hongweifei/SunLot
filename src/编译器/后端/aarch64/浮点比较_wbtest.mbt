/// 浮点比较谓词与条件码映射的单元测试（白盒）。

fn 指令字(asm : Assembler, index : Int) -> Int {
  let mut value = 0
  for i in 0..<4 {
    value = value | (asm.code[index * 4 + i].to_int() << (8 * i))
  }
  value
}

test "浮点比较：谓词映射排除无序（NaN）并保留不等于" {
  // FCMP 无序时 NZCV=0011：有序谓词必须选在无序下为假的条件码，
  // 不等于必须选在无序下为真的条件码。
  assert_true(cond_code(float_pred_cond(@ir.PEqual)) == 0)
  assert_true(cond_code(float_pred_cond(@ir.PNotEqual)) == 1)
  assert_true(cond_code(float_pred_cond(@ir.PLess)) == 4)
  assert_true(cond_code(float_pred_cond(@ir.PLessEqual)) == 9)
  assert_true(cond_code(float_pred_cond(@ir.PGreater)) == 12)
  assert_true(cond_code(float_pred_cond(@ir.PGreaterEqual)) == 10)
}

test "浮点比较：cset 编码与精度区分" {
  let asm = new_assembler()
  asm.cset_reg(9, float_pred_cond(@ir.PEqual))
  asm.cset_reg(9, float_pred_cond(@ir.PNotEqual))
  asm.cset_reg(9, float_pred_cond(@ir.PLess))
  asm.cset_reg(9, float_pred_cond(@ir.PLessEqual))
  asm.cset_reg(9, float_pred_cond(@ir.PGreater))
  asm.cset_reg(9, float_pred_cond(@ir.PGreaterEqual))
  assert_true(asm.code.length() == 24)
  // cset x9, eq / ne / mi / ls / gt / ge。
  assert_true(指令字(asm, 0) == 0x9A9F17E9)
  assert_true(指令字(asm, 1) == 0x9A9F07E9)
  assert_true(指令字(asm, 2) == 0x9A9F57E9)
  assert_true(指令字(asm, 3) == 0x9A9F87E9)
  assert_true(指令字(asm, 4) == 0x9A9FD7E9)
  assert_true(指令字(asm, 5) == 0x9A9FB7E9)
}

test "浮点比较：fcmp 按操作数精度选择单精度或双精度编码" {
  let asm = new_assembler()
  asm.fcmp(0, 1)
  asm.fcmp_s(0, 1)
  assert_true(asm.code.length() == 8)
  assert_true(指令字(asm, 0) == 0x1E612000)
  assert_true(指令字(asm, 1) == 0x1E212000)
}
