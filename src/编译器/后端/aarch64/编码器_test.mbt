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

test "编码器：向量访存、二元、一元与比较编码" {
  let asm = new_assembler()
  asm.ldr_q(0)
  asm.str_q(2)
  asm.vec_add_bits(8, 2, 0, 1)
  asm.vec_fadd(false, 2, 0, 1)
  asm.vec_fneg(true, 2, 0)
  asm.vec_and(2, 0, 1)
  asm.vec_mvn(2, 0)
  asm.vec_bic(2, 0, 1)
  asm.vec_smin_bits(8, 2, 0, 1)
  asm.vec_umax_bits(8, 2, 0, 1)
  asm.vec_cmeq_bits(8, 2, 0, 1)
  asm.vec_cmgt_bits(16, 2, 0, 1)
  asm.vec_cmhi_bits(32, 2, 0, 1)
  asm.vec_fcmeq(false, 2, 0, 1)
  asm.vec_fcmgt(true, 2, 0, 1)
  asm.vec_fcmge(false, 2, 0, 1)
  assert_eq(asm.code.length(), 16 * 4)
  assert_true(word_at(asm, 0) == 0x3DC00200)
  assert_true(word_at(asm, 1) == 0x3D800202)
  assert_true(word_at(asm, 2) == 0x4E218402)
  assert_true(word_at(asm, 3) == 0x4E21D402)
  assert_true(word_at(asm, 4) == 0x6EE0F802)
  assert_true(word_at(asm, 5) == 0x4E211C02)
  assert_true(word_at(asm, 6) == 0x6E205802)
  assert_true(word_at(asm, 7) == 0x4E611C02)
  assert_true(word_at(asm, 8) == 0x4E216C02)
  assert_true(word_at(asm, 9) == 0x6E216402)
  assert_true(word_at(asm, 10) == 0x6E218C02)
  assert_true(word_at(asm, 11) == 0x4E613402)
  assert_true(word_at(asm, 12) == 0x6EA13402)
  assert_true(word_at(asm, 13) == 0x4E21E402)
  assert_true(word_at(asm, 14) == 0x6EE1E402)
  assert_true(word_at(asm, 15) == 0x6E21E402)
}

test "编码器：向量立即移位、通道提取与标量移位编码" {
  let asm = new_assembler()
  asm.vec_shl_imm(8, 2, 0, 1)
  asm.vec_ushr_imm(8, 2, 0, 1)
  asm.vec_sshr_imm(8, 2, 0, 1)
  asm.vec_shl_imm(16, 2, 0, 5)
  asm.vec_ushr_imm(16, 2, 0, 5)
  asm.vec_shl_imm(32, 2, 0, 7)
  asm.vec_sshr_imm(32, 2, 0, 31)
  asm.vec_shl_imm(64, 2, 0, 9)
  asm.vec_ushr_imm(64, 2, 0, 63)
  asm.vec_umov(8, 0, 9, 0)
  asm.vec_umov(16, 3, 10, 1)
  asm.vec_umov(32, 2, 11, 2)
  asm.vec_umov(64, 0, 9, 0)
  asm.vec_umov(64, 1, 10, 1)
  asm.lsr_x_imm(9, 9, 7)
  asm.lsr_x_imm(10, 10, 63)
  asm.lsl_x_imm(10, 10, 1)
  asm.lsl_x_imm(9, 9, 15)
  assert_eq(asm.code.length(), 18 * 4)
  assert_true(word_at(asm, 0) == 0x4F095402)
  assert_true(word_at(asm, 1) == 0x6F0F0402)
  assert_true(word_at(asm, 2) == 0x4F0F0402)
  assert_true(word_at(asm, 3) == 0x4F155402)
  assert_true(word_at(asm, 4) == 0x6F1B0402)
  assert_true(word_at(asm, 5) == 0x4F275402)
  assert_true(word_at(asm, 6) == 0x4F210402)
  assert_true(word_at(asm, 7) == 0x4F495402)
  assert_true(word_at(asm, 8) == 0x6F410402)
  assert_true(word_at(asm, 9) == 0x0E013C09)
  assert_true(word_at(asm, 10) == 0x0E0E3C2A)
  assert_true(word_at(asm, 11) == 0x0E143C4B)
  assert_true(word_at(asm, 12) == 0x4E083C09)
  assert_true(word_at(asm, 13) == 0x4E183C2A)
  assert_true(word_at(asm, 14) == 0xD347FD29)
  assert_true(word_at(asm, 15) == 0xD37FFD4A)
  assert_true(word_at(asm, 16) == 0xD37FF94A)
  assert_true(word_at(asm, 17) == 0xD371C129)
}

test "编码器：字节乘法、位选通与 64 位无符号比较编码" {
  let asm = new_assembler()
  asm.vec_mul_bits(8, 2, 0, 1)
  asm.vec_bsl(2, 1, 0)
  asm.vec_cmgt_bits(64, 2, 0, 1)
  asm.vec_cmhi_bits(64, 2, 0, 1)
  asm.vec_cmhs_bits(64, 2, 0, 1)
  assert_eq(asm.code.length(), 5 * 4)
  // mul v2.16b,v0.16b,v1.16b = 0x4E219C02
  assert_true(word_at(asm, 0) == 0x4E219C02)
  // bsl v2.16b,v1.16b,v0.16b = 0x6E601C22
  assert_true(word_at(asm, 1) == 0x6E601C22)
  // cmgt/cmhi/cmhs v2.2d,v0.2d,v1.2d
  assert_true(word_at(asm, 2) == 0x4EE13402)
  assert_true(word_at(asm, 3) == 0x6EE13402)
  assert_true(word_at(asm, 4) == 0x6EE13C02)
}

test "编码器：向量通用基址装载与存储编码" {
  let asm = new_assembler()
  asm.ldr_q_reg(0, 9)
  asm.str_q_reg(0, 9)
  assert_eq(asm.code.length(), 2 * 4)
  // ldr q0, [x9] = 0x3DC00120；str q0, [x9] = 0x3D800120。
  assert_true(word_at(asm, 0) == 0x3DC00120)
  assert_true(word_at(asm, 1) == 0x3D800120)
}
