/// AArch64 编码器单元测试。

fn word_at(asm : Assembler, index : Int) -> Int {
  let mut value = 0
  for i in 0..<4 {
    value = value | (asm.code[index * 4 + i].to_int() << (8 * i))
  }
  value
}

test "编码器：整数算术与逻辑指令编码" {
  let asm = new_assembler()
  asm.add_reg(0, 1, 2)
  asm.sub_reg(0, 1, 2)
  asm.mul_reg(0, 1, 2)
  asm.sdiv_reg(0, 1, 2)
  asm.udiv_reg(0, 1, 2)
  asm.msub_reg(0, 1, 2, 3)
  asm.add_reg_lsl(0, 1, 2, 1)
  assert_true(word_at(asm, 0) == 0x8B020020)
  assert_true(word_at(asm, 1) == 0xCB020020)
  assert_true(word_at(asm, 2) == 0x9B027C20)
  assert_true(word_at(asm, 3) == 0x9AC20C20)
  assert_true(word_at(asm, 4) == 0x9AC20820)
  assert_true(word_at(asm, 5) == 0x9B028C20)
  assert_true(word_at(asm, 6) == 0x8B020420)
}

test "编码器：比较、条件置位与条件分支编码" {
  let asm = new_assembler()
  asm.cmp_reg(0, 1)
  asm.cset_reg(0, CEq)
  asm.cset_reg(1, CNe)
  asm.cset_reg(2, CLt)
  assert_true(word_at(asm, 0) == 0xEB01001F)
  assert_true(word_at(asm, 1) == 0x9A9F17E0)
  assert_true(word_at(asm, 2) == 0x9A9F07E1)
  assert_true(word_at(asm, 3) == 0x9A9FA7E2)
}

test "编码器：局部标号回填" {
  let asm = new_assembler()
  asm.define_label("起点")
  asm.add_imm(0, 0, 1)
  ignore(asm.b_placeholder("起点"))
  ignore(asm.cbz_placeholder(0, "起点"))
  asm.resolve_labels()
  assert_true(word_at(asm, 0) == 0x91000400)
  assert_true(word_at(asm, 1) == 0x17FFFFFF)
  assert_true(word_at(asm, 2) == 0xB4FFFFC0)
}

test "编码器：函数序言与访存编码" {
  let asm = new_assembler()
  asm.stp_pre_sp(29, 30, -16)
  asm.add_imm(29, 31, 0)
  asm.ldr_u64(0, 16)
  asm.str_u64(1, 16)
  asm.ldr_fp(0, 16)
  asm.str_fp(0, 16)
  asm.ldp_post_sp(29, 30, 16)
  assert_true(word_at(asm, 0) == 0xA9BF7BFD)
  assert_true(word_at(asm, 1) == 0x910003FD)
  assert_true(word_at(asm, 2) == 0xF8400200)
  assert_true(word_at(asm, 3) == 0xF8000201)
  assert_true(word_at(asm, 4) == 0xFC400200)
  assert_true(word_at(asm, 5) == 0xFC000200)
  assert_true(word_at(asm, 6) == 0xA8C17BFD)
}

test "编码器：单精度浮点与转换编码" {
  let asm = new_assembler()
  asm.fadd_s(0, 1, 2)
  asm.fsub_s(0, 1, 2)
  asm.fmul_s(0, 1, 2)
  asm.fdiv_s(0, 1, 2)
  asm.fcmp_s(0, 1)
  asm.fneg_s(0, 1)
  asm.scvtf_s(0, 1)
  asm.fcvtzs_s(0, 1)
  asm.fmov_w_s(0, 1)
  assert_true(word_at(asm, 0) == 0x1E222820)
  assert_true(word_at(asm, 1) == 0x1E223820)
  assert_true(word_at(asm, 2) == 0x1E220820)
  assert_true(word_at(asm, 3) == 0x1E221820)
  assert_true(word_at(asm, 4) == 0x1E212000)
  assert_true(word_at(asm, 5) == 0x1E214020)
  assert_true(word_at(asm, 6) == 0x9E220020)
  assert_true(word_at(asm, 7) == 0x9E380020)
  assert_true(word_at(asm, 8) == 0x1E260020)
}

test "编码器：绝对地址占位记录修正" {
  let asm = new_assembler()
  let start = asm.mov_abs_placeholder(16, @backend.FAbs64, @backend.FFunc(3), 0)
  assert_true(start == 0)
  assert_true(asm.code.length() == 16)
  assert_true(asm.fixups.length() == 1)
  assert_true(asm.fixups[0].offset == 0)
}
