/// ELF64 可执行文件写出器。
///
/// 生成静态 ET_EXEC 布局，仅使用固定段、入口代码与直接系统调用。
/// 布局：ELF 头与三个程序头、入口代码、代码段、按页对齐的数据段。
/// 入口代码保持栈 16 字节对齐，调用入口函数，并以返回值为退出状态调用 exit_group。

const BASE_ADDR : UInt64 = 0x400000UL
const PROGRAM_HEADER_COUNT : Int = 3

/// 构造 x86_64 入口代码：读取初始栈 argc/argv/envp，对齐栈后调用入口，退出并停机。
fn build_stub_x86_64(entry_vaddr : UInt64, entry_func_vaddr : UInt64) -> Array[Byte] {
  let stub : Array[Byte] = []
  // mov rdi, [rsp]（argc）
  stub.push((0x48).to_byte())
  stub.push((0x8B).to_byte())
  stub.push((0x3C).to_byte())
  stub.push((0x24).to_byte())
  // lea rsi, [rsp + 8]（argv）
  stub.push((0x48).to_byte())
  stub.push((0x8D).to_byte())
  stub.push((0x74).to_byte())
  stub.push((0x24).to_byte())
  stub.push((0x08).to_byte())
  // lea rdx, [rsi + rdi * 8 + 8]（envp）
  stub.push((0x48).to_byte())
  stub.push((0x8D).to_byte())
  stub.push((0x54).to_byte())
  stub.push((0xFD).to_byte())
  stub.push((0x08).to_byte())
  // and rsp, -16
  stub.push((0x48).to_byte())
  stub.push((0x83).to_byte())
  stub.push((0xE4).to_byte())
  stub.push((0xF0).to_byte())
  // call rel32
  stub.push((0xE8).to_byte())
  for _ in 0..<4 {
    stub.push((0).to_byte())
  }
  stub.push((0x89).to_byte())
  stub.push((0xC7).to_byte())
  stub.push((0xB8).to_byte())
  stub.push((0xE7).to_byte())
  stub.push((0x00).to_byte())
  stub.push((0x00).to_byte())
  stub.push((0x00).to_byte())
  stub.push((0x0F).to_byte())
  stub.push((0x05).to_byte())
  stub.push((0x0F).to_byte())
  stub.push((0x0B).to_byte())
  let stub_call_field_addr = entry_vaddr + 19UL
  let stub_rel = entry_func_vaddr.to_int64() - (stub_call_field_addr + 4UL).to_int64()
  for i in 0..<4 {
    stub[19 + i] = ((stub_rel.to_int() >> (8 * i)) & 0xFF).to_byte()
  }
  stub
}

/// 构造 AArch64 入口代码：读取 argc/argv/envp 后调用入口函数，并以 exit_group 退出。
fn build_stub_aarch64(entry_vaddr : UInt64, entry_func_vaddr : UInt64) -> Array[Byte] {
  let stub : Array[Byte] = []
  // ldr x0, [sp]
  append_u32(stub, 0xF94003E0)
  // add x1, sp, #8
  append_u32(stub, 0x910023E1)
  // add x2, x1, x0, lsl #3
  append_u32(stub, 0x8B000C22)
  // add x2, x2, #8
  append_u32(stub, 0x91002042)
  // bl 入口函数
  let bl_offset = stub.length()
  append_u32(stub, 0x94000000)
  // mov x8, #94 (exit_group)
  append_u32(stub, 0xD2800BC8)
  // svc #0
  append_u32(stub, 0xD4000001)
  let delta = entry_func_vaddr.to_int64() - (entry_vaddr + bl_offset.to_int64().reinterpret_as_uint64()).to_int64()
  let imm26 = (delta >> 2).to_int() & 0x03FFFFFF
  put_u32(stub, bl_offset, 0x94000000 | imm26)
  stub
}

fn write_elf64_generic(
  compiled : @backend.CompiledCode,
  data : @backend.DataLayout,
  machine : Int,
  stub_size : Int,
  is_aarch64 : Bool,
  build_stub : (UInt64, UInt64) -> Array[Byte],
) -> Array[Byte] {
  if compiled.imports.length() > 0 {
    // 存在外部导入时切换为动态 ET_EXEC 布局；静态路径不再接受导入重定位。
    return write_elf64_dynamic(compiled, data, machine, stub_size, is_aarch64, build_stub)
  }
  if compiled.entry_func < 0 || compiled.entry_func >= compiled.func_offsets.length() {
    abort("ELF64 写出器：入口函数编号越界。")
  }
  if compiled.func_offsets[compiled.entry_func] < 0 {
    abort("ELF64 写出器：入口函数没有代码偏移。")
  }
  let header_end = ELF_HEADER_SIZE + PROGRAM_HEADER_COUNT * PROGRAM_HEADER_SIZE
  let stub_offset = align_up(header_end, 16)
  let code_offset = align_up(stub_offset + stub_size, 16)
  let code_end = code_offset + compiled.code.length()
  let data_offset = align_up(code_end, ELF_PAGE_SIZE)
  let code_vaddr = BASE_ADDR + code_offset.to_int64().reinterpret_as_uint64()
  let data_vaddr = BASE_ADDR + data_offset.to_int64().reinterpret_as_uint64()
  let entry_vaddr = BASE_ADDR + stub_offset.to_int64().reinterpret_as_uint64()
  let entry_func_vaddr = code_vaddr +
    entry_offset_for_compiled(compiled).to_int64().reinterpret_as_uint64()
  let stub = build_stub(entry_vaddr, entry_func_vaddr)

  // 复制代码并回填模块级重定位。
  let code : Array[Byte] = []
  for b in compiled.code {
    code.push(b)
  }
  for fixup in compiled.fixups {
    let target_base = match fixup.target {
      @backend.FConst(index) => {
        if index < 0 || index >= data.const_offsets.length() || data.const_offsets[index] < 0 {
          abort("ELF64 写出器：常量池修正目标越界。")
        }
        data_vaddr + data.const_offsets[index].to_int64().reinterpret_as_uint64()
      }
      @backend.FGlobal(index) => {
        if index < 0 || index >= data.global_offsets.length() || data.global_offsets[index] < 0 {
          abort("ELF64 写出器：全局变量修正目标越界。")
        }
        data_vaddr + data.global_offsets[index].to_int64().reinterpret_as_uint64()
      }
      @backend.FFunc(index) => {
        if index < 0 || index >= compiled.func_offsets.length() || compiled.func_offsets[index] < 0 {
          abort("ELF64 写出器：函数修正目标越界。")
        }
        code_vaddr + compiled.func_offsets[index].to_int64().reinterpret_as_uint64()
      }
      @backend.FExternal(_) =>
        abort("ELF64 写出器：静态 ELF 不支持外部导入重定位（导入表存在时应走动态写出器）。")
    }
    apply_fixup_to_code(code, fixup, target_base, code_vaddr, is_aarch64, "ELF64 写出器")
  }

  // 组装输出文件。
  let out : Array[Byte] = []
  append_zeros(out, ELF_HEADER_SIZE)
  write_elf64_header(
    out,
    machine,
    entry_vaddr,
    ELF_HEADER_SIZE.to_int64().reinterpret_as_uint64(),
    0UL,
    PROGRAM_HEADER_COUNT,
    0,
    0,
  )

  // 程序头。
  append_zeros(out, PROGRAM_HEADER_COUNT * PROGRAM_HEADER_SIZE)
  // PT_LOAD 可执行段：覆盖头部、入口代码与代码。
  write_elf64_program_header(out, 0, 1, 5, 0, BASE_ADDR, data_offset, data_offset, ELF_PAGE_SIZE)
  // PT_LOAD 可读写数据段。
  write_elf64_program_header(
    out,
    1,
    1,
    6,
    data_offset,
    data_vaddr,
    data.data.length(),
    data.data.length(),
    ELF_PAGE_SIZE,
  )
  // PT_GNU_STACK 不可执行栈。
  write_elf64_program_header(out, 2, 0x6474E551, 6, 0, 0UL, 0, 0, 16)

  // 入口代码与代码。
  while out.length() < stub_offset {
    out.push((0).to_byte())
  }
  append_bytes(out, stub)
  while out.length() < code_offset {
    out.push((0).to_byte())
  }
  append_bytes(out, code)
  while out.length() < data_offset {
    out.push((0).to_byte())
  }
  append_bytes(out, data.data)
  out
}

/// 写出 x86_64 ELF64 可执行文件字节。
pub fn write_elf64(compiled : @backend.CompiledCode, data : @backend.DataLayout) -> Array[Byte] {
  write_elf64_generic(compiled, data, 62, 34, false, build_stub_x86_64)
}

/// 写出 AArch64 ELF64 可执行文件字节。
pub fn write_elf64_aarch64(
  compiled : @backend.CompiledCode,
  data : @backend.DataLayout,
) -> Array[Byte] {
  write_elf64_generic(compiled, data, 183, 28, true, build_stub_aarch64)
}
