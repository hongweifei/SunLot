/// ELF64 可执行文件写出器。
///
/// 生成静态 ET_EXEC 布局，仅使用固定段、入口桩与直接系统调用。
/// 布局：ELF 头与三个程序头、入口桩、代码段、按页对齐的数据段。
/// 入口桩保持栈 16 字节对齐，调用入口函数，并以返回值为退出状态调用 exit_group。

const BASE_ADDR : UInt64 = 0x400000UL
const PAGE_SIZE : Int = 0x1000
const ELF_HEADER_SIZE : Int = 64
const PROGRAM_HEADER_SIZE : Int = 56
const PROGRAM_HEADER_COUNT : Int = 3

fn put_u16(out : Array[Byte], offset : Int, value : Int) -> Unit {
  out[offset] = (value & 0xFF).to_byte()
  out[offset + 1] = ((value >> 8) & 0xFF).to_byte()
}

fn put_u32(out : Array[Byte], offset : Int, value : Int) -> Unit {
  for i in 0..<4 {
    out[offset + i] = ((value >> (8 * i)) & 0xFF).to_byte()
  }
}

fn put_u64(out : Array[Byte], offset : Int, value : UInt64) -> Unit {
  for i in 0..<8 {
    out[offset + i] = ((value >> (8 * i)) & 0xFFUL).to_int().to_byte()
  }
}

fn append_bytes(out : Array[Byte], bytes : Array[Byte]) -> Unit {
  for b in bytes {
    out.push(b)
  }
}

fn append_zeros(out : Array[Byte], count : Int) -> Unit {
  for _ in 0..<count {
    out.push((0).to_byte())
  }
}

fn align_up_int(value : Int, align : Int) -> Int {
  let rem = value % align
  if rem == 0 {
    value
  } else {
    value + (align - rem)
  }
}

fn write_program_header(
  out : Array[Byte],
  index : Int,
  p_type : Int,
  p_flags : Int,
  p_offset : Int,
  p_vaddr : UInt64,
  p_filesz : Int,
  p_memsz : Int,
  p_align : Int,
) -> Unit {
  let base = ELF_HEADER_SIZE + index * PROGRAM_HEADER_SIZE
  put_u32(out, base, p_type)
  put_u32(out, base + 4, p_flags)
  put_u64(out, base + 8, p_offset.to_int64().reinterpret_as_uint64())
  put_u64(out, base + 16, p_vaddr)
  put_u64(out, base + 24, p_vaddr)
  put_u64(out, base + 32, p_filesz.to_int64().reinterpret_as_uint64())
  put_u64(out, base + 40, p_memsz.to_int64().reinterpret_as_uint64())
  put_u64(out, base + 48, p_align.to_int64().reinterpret_as_uint64())
}

fn get_u32(bytes : Array[Byte], offset : Int) -> Int {
  let mut value = 0
  for i in 0..<4 {
    value = value | (bytes[offset + i].to_int() << (8 * i))
  }
  value
}

fn put_u32_value(out : Array[Byte], offset : Int, value : Int) -> Unit {
  for i in 0..<4 {
    out[offset + i] = ((value >> (8 * i)) & 0xFF).to_byte()
  }
}

/// 回填 AArch64 的 movz/movk 绝对地址序列。
fn patch_aarch64_abs64(code : Array[Byte], offset : Int, target : UInt64) -> Unit {
  if offset < 0 || offset + 16 > code.length() {
    abort("ELF64 写出器：AArch64 绝对地址修正偏移越界。")
  }
  for i in 0..<4 {
    let pos = offset + i * 4
    let instr = get_u32(code, pos)
    let chunk = ((target >> (16 * i)) & 0xFFFFUL).to_int()
    let patched = (instr & (0xFFFF << 5).lnot()) | (chunk << 5)
    put_u32_value(code, pos, patched)
  }
}

/// 构造 x86_64 入口桩：读取初始栈 argc/argv，对齐栈后调用入口，退出并停机。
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
  let stub_call_field_addr = entry_vaddr + 14UL
  let stub_rel = entry_func_vaddr.to_int64() - (stub_call_field_addr + 4UL).to_int64()
  for i in 0..<4 {
    stub[14 + i] = ((stub_rel.to_int() >> (8 * i)) & 0xFF).to_byte()
  }
  stub
}

fn entry_offset_for_compiled(compiled : @backend.CompiledCode) -> Int {
  for i in 0..<compiled.functions.length() {
    let f = compiled.functions[i]
    if (f.name == "运行库_运行入口" || f.symbol == "运行库_运行入口" ||
      f.symbol == "sunlot_运行库_运行入口") && f.code_offset >= 0 {
      return f.code_offset
    }
  }
  compiled.func_offsets[compiled.entry_func]
}

fn push_u32(out : Array[Byte], value : Int) -> Unit {
  for i in 0..<4 {
    out.push(((value >> (8 * i)) & 0xFF).to_byte())
  }
}

/// 构造 AArch64 入口桩：读取 argc/argv/envp 后调用入口函数，并以 exit_group 退出。
fn build_stub_aarch64(entry_vaddr : UInt64, entry_func_vaddr : UInt64) -> Array[Byte] {
  let stub : Array[Byte] = []
  // ldr x0, [sp]
  push_u32(stub, 0xF94003E0)
  // add x1, sp, #8
  push_u32(stub, 0x910023E1)
  // add x2, x1, x0, lsl #3
  push_u32(stub, 0x8B000C22)
  // add x2, x2, #8
  push_u32(stub, 0x91002042)
  // bl 入口函数
  let bl_offset = stub.length()
  push_u32(stub, 0x94000000)
  // mov x8, #94 (exit_group)
  push_u32(stub, 0xD2800BC8)
  // svc #0
  push_u32(stub, 0xD4000001)
  let delta = entry_func_vaddr.to_int64() - (entry_vaddr + bl_offset.to_int64().reinterpret_as_uint64()).to_int64()
  let imm26 = (delta >> 2).to_int() & 0x03FFFFFF
  put_u32_value(stub, bl_offset, 0x94000000 | imm26)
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
  if compiled.entry_func < 0 || compiled.entry_func >= compiled.func_offsets.length() {
    abort("ELF64 写出器：入口函数编号越界。")
  }
  if compiled.func_offsets[compiled.entry_func] < 0 {
    abort("ELF64 写出器：入口函数没有代码偏移。")
  }
  let header_end = ELF_HEADER_SIZE + PROGRAM_HEADER_COUNT * PROGRAM_HEADER_SIZE
  let stub_offset = align_up_int(header_end, 16)
  let code_offset = align_up_int(stub_offset + stub_size, 16)
  let code_end = code_offset + compiled.code.length()
  let data_offset = align_up_int(code_end, PAGE_SIZE)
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
      @backend.FExternal(_) => abort("ELF64 写出器：静态 ELF 不支持外部导入重定位。")
    }
    let target = target_base + fixup.addend.to_int64().reinterpret_as_uint64()
    match fixup.kind {
      @backend.FAbs64 => {
        if is_aarch64 {
          patch_aarch64_abs64(code, fixup.offset, target)
        } else {
          if fixup.offset < 0 || fixup.offset + 8 > code.length() {
            abort("ELF64 写出器：八字节修正偏移越界。")
          }
          put_u64(code, fixup.offset, target)
        }
      }
      @backend.FRel32 => {
        if fixup.offset < 0 || fixup.offset + 4 > code.length() {
          abort("ELF64 写出器：四字节修正偏移越界。")
        }
        let field_addr = code_vaddr + fixup.offset.to_int64().reinterpret_as_uint64()
        let rel = target.to_int64() - (field_addr + 4UL).to_int64()
        put_u32(code, fixup.offset, rel.to_int())
      }
    }
  }

  // 组装输出文件。
  let out : Array[Byte] = []
  append_zeros(out, ELF_HEADER_SIZE)
  // e_ident
  out[0] = (0x7F).to_byte()
  out[1] = (0x45).to_byte() // E
  out[2] = (0x4C).to_byte() // L
  out[3] = (0x46).to_byte() // F
  out[4] = (2).to_byte() // ELFCLASS64
  out[5] = (1).to_byte() // ELFDATA2LSB
  out[6] = (1).to_byte() // EV_CURRENT
  out[7] = (0).to_byte() // ELFOSABI_NONE
  // e_type=ET_EXEC, e_machine 按目标架构, e_version=1
  put_u16(out, 16, 2)
  put_u16(out, 18, machine)
  put_u32(out, 20, 1)
  put_u64(out, 24, entry_vaddr)
  put_u64(out, 32, ELF_HEADER_SIZE.to_int64().reinterpret_as_uint64())
  put_u64(out, 40, 0UL)
  put_u32(out, 48, 0)
  put_u16(out, 52, ELF_HEADER_SIZE)
  put_u16(out, 54, PROGRAM_HEADER_SIZE)
  put_u16(out, 56, PROGRAM_HEADER_COUNT)
  put_u16(out, 58, 64)
  put_u16(out, 60, 0)
  put_u16(out, 62, 0)

  // 程序头。
  append_zeros(out, PROGRAM_HEADER_COUNT * PROGRAM_HEADER_SIZE)
  // PT_LOAD 可执行段：覆盖头部、入口桩与代码。
  write_program_header(out, 0, 1, 5, 0, BASE_ADDR, data_offset, data_offset, PAGE_SIZE)
  // PT_LOAD 可读写数据段。
  write_program_header(
    out,
    1,
    1,
    6,
    data_offset,
    data_vaddr,
    data.data.length(),
    data.data.length(),
    PAGE_SIZE,
  )
  // PT_GNU_STACK 不可执行栈。
  write_program_header(out, 2, 0x6474E551, 6, 0, 0UL, 0, 0, 16)

  // 入口桩与代码。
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
  write_elf64_generic(compiled, data, 62, 29, false, build_stub_x86_64)
}

/// 写出 AArch64 ELF64 可执行文件字节。
pub fn write_elf64_aarch64(
  compiled : @backend.CompiledCode,
  data : @backend.DataLayout,
) -> Array[Byte] {
  write_elf64_generic(compiled, data, 183, 28, true, build_stub_aarch64)
}
