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

test "编码器：向量指令编码" {
  let asm = new_assembler()
  asm.movdqu_xmm_mem_rbp(0, -32)
  asm.pshufd_reg_imm(2, 0, 0x4E)
  asm.padd_b(0, 1)
  asm.pmulld_reg_reg(0, 1)
  asm.pslld_imm(0, 3)
  asm.pcmpeqq_reg_reg(0, 1)
  assert_eq(asm.code.length(), 8 + 5 + 4 + 5 + 5 + 5)
  // movdqu xmm0, [rbp-32] = f3 0f 6f 85 e0 ff ff ff
  assert_true(asm.code[0].to_int() == 0xF3 && asm.code[1].to_int() == 0x0F)
  assert_true(asm.code[2].to_int() == 0x6F && asm.code[3].to_int() == 0x85)
  assert_true(asm.code[4].to_int() == 0xE0 && asm.code[7].to_int() == 0xFF)
  // pshufd xmm2, xmm0, 0x4e = 66 0f 70 d0 4e
  assert_true(asm.code[8].to_int() == 0x66 && asm.code[9].to_int() == 0x0F)
  assert_true(asm.code[10].to_int() == 0x70 && asm.code[11].to_int() == 0xD0)
  assert_true(asm.code[12].to_int() == 0x4E)
  // paddb xmm0, xmm1 = 66 0f fc c1
  assert_true(asm.code[13].to_int() == 0x66 && asm.code[14].to_int() == 0x0F)
  assert_true(asm.code[15].to_int() == 0xFC && asm.code[16].to_int() == 0xC1)
  // pmulld xmm0, xmm1 = 66 0f 38 40 c1
  assert_true(asm.code[17].to_int() == 0x66 && asm.code[18].to_int() == 0x0F)
  assert_true(asm.code[19].to_int() == 0x38 && asm.code[20].to_int() == 0x40 && asm.code[21].to_int() == 0xC1)
  // pslld xmm0, 3 = 66 0f 72 f0 03
  assert_true(asm.code[22].to_int() == 0x66 && asm.code[23].to_int() == 0x0F)
  assert_true(asm.code[24].to_int() == 0x72 && asm.code[25].to_int() == 0xF0 && asm.code[26].to_int() == 0x03)
  // pcmpeqq xmm0, xmm1 = 66 0f 38 29 c1
  assert_true(asm.code[27].to_int() == 0x66 && asm.code[29].to_int() == 0x38)
  assert_true(asm.code[30].to_int() == 0x29 && asm.code[31].to_int() == 0xC1)
  let asm2 = new_assembler()
  asm2.vec_cmp_ps(0, 1, 0)
  asm2.pcmpgtq_reg_reg(0, 0)
  asm2.movmskps_eax_xmm(0)
  asm2.packsswb_reg_reg(0, 0)
  asm2.vec_xor_pd(0, 2)
  asm2.and_eax_imm32(0xFF)
  assert_true(asm2.code.length() == 4 + 5 + 3 + 4 + 4 + 5)
  // cmpps xmm0, xmm1, 0 = 0f c2 c1 00
  assert_true(asm2.code[0].to_int() == 0x0F && asm2.code[1].to_int() == 0xC2)
  assert_true(asm2.code[2].to_int() == 0xC1 && asm2.code[3].to_int() == 0x00)
  // pcmpgtq xmm0, xmm0 = 66 0f 38 37 c0
  assert_true(asm2.code[4].to_int() == 0x66 && asm2.code[7].to_int() == 0x37 && asm2.code[8].to_int() == 0xC0)
  // movmskps eax, xmm0 = 0f 50 c0
  assert_true(asm2.code[9].to_int() == 0x0F && asm2.code[10].to_int() == 0x50 && asm2.code[11].to_int() == 0xC0)
  // packsswb xmm0, xmm0 = 66 0f 63 c0
  assert_true(asm2.code[12].to_int() == 0x66 && asm2.code[13].to_int() == 0x0F && asm2.code[14].to_int() == 0x63 && asm2.code[15].to_int() == 0xC0)
  // xorpd xmm0, xmm2 = 66 0f 57 c2
  assert_true(asm2.code[16].to_int() == 0x66 && asm2.code[17].to_int() == 0x0F && asm2.code[18].to_int() == 0x57 && asm2.code[19].to_int() == 0xC2)
  // and eax, imm32 = 25 ff 00 00 00
  assert_true(asm2.code[20].to_int() == 0x25 && asm2.code[21].to_int() == 0xFF && asm2.code[24].to_int() == 0x00)
}

test "编码器：字节通道打包、解包与高位寄存器选通编码" {
  let asm = new_assembler()
  asm.movdqa_reg_reg(15, 2)
  asm.punpcklbw_reg_reg(2, 2)
  asm.punpckhbw_reg_reg(4, 4)
  asm.packuswb_reg_reg(2, 4)
  asm.pandn_reg_reg(15, 1)
  asm.por_reg_reg(3, 15)
  assert_eq(asm.code.length(), 5 + 4 + 4 + 4 + 5 + 5)
  // movdqa xmm15, xmm2 = 66 44 0f 6f fa
  assert_true(asm.code[0].to_int() == 0x66 && asm.code[1].to_int() == 0x44)
  assert_true(asm.code[2].to_int() == 0x0F && asm.code[3].to_int() == 0x6F && asm.code[4].to_int() == 0xFA)
  // punpcklbw xmm2, xmm2 = 66 0f 60 d2
  assert_true(asm.code[5].to_int() == 0x66 && asm.code[7].to_int() == 0x60 && asm.code[8].to_int() == 0xD2)
  // punpckhbw xmm4, xmm4 = 66 0f 68 e4
  assert_true(asm.code[9].to_int() == 0x66 && asm.code[11].to_int() == 0x68 && asm.code[12].to_int() == 0xE4)
  // packuswb xmm2, xmm4 = 66 0f 67 d4
  assert_true(asm.code[13].to_int() == 0x66 && asm.code[15].to_int() == 0x67 && asm.code[16].to_int() == 0xD4)
  // pandn xmm15, xmm1 = 66 44 0f df f9
  assert_true(asm.code[17].to_int() == 0x66 && asm.code[18].to_int() == 0x44)
  assert_true(asm.code[19].to_int() == 0x0F && asm.code[20].to_int() == 0xDF && asm.code[21].to_int() == 0xF9)
  // por xmm3, xmm15 = 66 41 0f eb df
  assert_true(asm.code[22].to_int() == 0x66 && asm.code[23].to_int() == 0x41)
  assert_true(asm.code[24].to_int() == 0x0F && asm.code[25].to_int() == 0xEB && asm.code[26].to_int() == 0xDF)
}

test "编码器：向量通用基址内存访问编码" {
  let asm = new_assembler()
  asm.movdqu_xmm_mem_reg(0, RAX, 0)
  asm.movdqu_mem_reg_xmm(RDX, 8, 0)
  assert_eq(asm.code.length(), 8 + 8)
  // movdqu xmm0, [rax+0] = f3 0f 6f 80 00 00 00 00
  assert_true(asm.code[0].to_int() == 0xF3 && asm.code[1].to_int() == 0x0F)
  assert_true(asm.code[2].to_int() == 0x6F && asm.code[3].to_int() == 0x80)
  assert_true(asm.code[4].to_int() == 0 && asm.code[7].to_int() == 0)
  // movdqu [rdx+8], xmm0 = f3 0f 7f 82 08 00 00 00
  assert_true(asm.code[8].to_int() == 0xF3 && asm.code[9].to_int() == 0x0F)
  assert_true(asm.code[10].to_int() == 0x7F && asm.code[11].to_int() == 0x82)
  assert_true(asm.code[12].to_int() == 8 && asm.code[15].to_int() == 0)
}
