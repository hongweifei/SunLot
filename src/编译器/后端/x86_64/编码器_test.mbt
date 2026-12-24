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

test "编码器：浮点比较与零扩展字节编码" {
  let asm = new_assembler()
  // ucomisd xmm0, xmm1 与 ucomiss xmm0, xmm1。
  asm.ucomisd(0, 1)
  asm.ucomiss(0, 1)
  // movzx rax, al 与 movzx rcx, al。
  asm.movzx_rax_al()
  asm.movzx_rcx_al()
  // setcc al 的两个分部：有序判定 setnp 与无序判定 setp。
  asm.setcc_al(CNoParity)
  asm.setcc_al(CParity)
  // ucomisd 4 字节、ucomiss 3 字节、两条 movzx 各 4 字节、两条 setcc 各 3 字节。
  assert_true(asm.code.length() == 21)
  assert_true(asm.code[0].to_int() == 0x66)
  assert_true(asm.code[1].to_int() == 0x0F)
  assert_true(asm.code[2].to_int() == 0x2E)
  assert_true(asm.code[3].to_int() == 0xC1)
  assert_true(asm.code[4].to_int() == 0x0F)
  assert_true(asm.code[5].to_int() == 0x2E)
  assert_true(asm.code[6].to_int() == 0xC1)
  // movzx rax, al：REX.W + 0F B6 C0。
  assert_true(asm.code[7].to_int() == 0x48)
  assert_true(asm.code[8].to_int() == 0x0F)
  assert_true(asm.code[9].to_int() == 0xB6)
  assert_true(asm.code[10].to_int() == 0xC0)
  // movzx rcx, al：ModRM 目标字段为 rcx、源字段为 al，即 0xC8；
  // 曾错误编码为 0xC9（movzx rcx, cl），使浮点比较混入 cl 的杂值。
  assert_true(asm.code[11].to_int() == 0x48)
  assert_true(asm.code[12].to_int() == 0x0F)
  assert_true(asm.code[13].to_int() == 0xB6)
  assert_true(asm.code[14].to_int() == 0xC8)
  // setnp al 与 setp al。
  assert_true(asm.code[15].to_int() == 0x0F)
  assert_true(asm.code[16].to_int() == 0x9B)
  assert_true(asm.code[17].to_int() == 0xC0)
  assert_true(asm.code[18].to_int() == 0x0F)
  assert_true(asm.code[19].to_int() == 0x9A)
  assert_true(asm.code[20].to_int() == 0xC0)
}
