/// x86_64 编码器单元测试。

test "编码器：mov_reg_imm64" {
  let asm = new_assembler()
  asm.mov_reg_imm64(RAX, 0x1122334455667788UL)
  assert_true(asm.code.length() == 10)
  assert_true(asm.code[0].to_int() == 0x48)
  assert_true(asm.code[1].to_int() == 0xB8)
  assert_true(asm.code[2].to_int() == 0x88)
  assert_true(asm.code[9].to_int() == 0x11)
}

test "编码器：局部标号回填" {
  let asm = new_assembler()
  asm.define_label("起点")
  let offset = asm.jmp_rel32_placeholder()
  asm.add_label_fixup(offset, "起点")
  asm.resolve_labels()
  assert_true(asm.code.length() == 5)
  assert_true(asm.code[0].to_int() == 0xE9)
  assert_true(asm.code[1].to_int() == 0xFB)
  assert_true(asm.code[4].to_int() == 0xFF)
}

test "编码器：算术指令编码" {
  let asm = new_assembler()
  asm.add_reg_reg(RAX, RCX)
  asm.sub_reg_reg(RAX, RDX)
  asm.imul_reg_reg(RAX, RCX)
  assert_true(asm.code.length() == 10)
  assert_true(asm.code[0].to_int() == 0x48)
  assert_true(asm.code[1].to_int() == 0x01)
  assert_true(asm.code[2].to_int() == 0xC8)
  assert_true(asm.code[3].to_int() == 0x48)
  assert_true(asm.code[4].to_int() == 0x29)
  assert_true(asm.code[5].to_int() == 0xD0)
}

test "编码器：比较立即数与多路跳转辅助" {
  let asm = new_assembler()
  asm.cmp_rax_imm32(42)
  assert_true(asm.code.length() == 6)
  assert_true(asm.code[0].to_int() == 0x48)
  assert_true(asm.code[1].to_int() == 0x3D)
  assert_true(asm.code[2].to_int() == 42)
  assert_true(asm.code[5].to_int() == 0)
}
