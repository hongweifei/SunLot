/// 目标映像写出公共辅助。
///
/// 统一小端整数读写、对齐、字节追加、入口偏移查找、AArch64 绝对地址回填
/// 与重定位字段修正，供 ELF64、PE32+、Mach-O 64 与裸机 ELF64 写出器共用。

fn align_up(value : Int, align : Int) -> Int {
  let rem = value % align
  if rem == 0 {
    value
  } else {
    value + (align - rem)
  }
}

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

fn get_u32(bytes : Array[Byte], offset : Int) -> Int {
  let mut value = 0
  for i in 0..<4 {
    value = value | (bytes[offset + i].to_int() << (8 * i))
  }
  value
}

fn append_u32(out : Array[Byte], value : Int) -> Unit {
  for i in 0..<4 {
    out.push(((value >> (8 * i)) & 0xFF).to_byte())
  }
}

fn append_u64(out : Array[Byte], value : UInt64) -> Unit {
  for i in 0..<8 {
    out.push(((value >> (8 * i)) & 0xFFUL).to_int().to_byte())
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

fn append_bytes_at(out : Array[Byte], offset : Int, bytes : Array[Byte]) -> Unit {
  if offset < 0 || offset + bytes.length() > out.length() {
    abort("格式写出器：写入区间越界。")
  }
  for i in 0..<bytes.length() {
    out[offset + i] = bytes[i]
  }
}

fn write_string(out : Array[Byte], offset : Int, text : String) -> Unit {
  for i in 0..<text.length() {
    out[offset + i] = text.at(i).to_int().to_byte()
  }
}

fn append_string(out : Array[Byte], text : String) -> Unit {
  for i in 0..<text.length() {
    out.push(text.at(i).to_int().to_byte())
  }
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

/// 回填 AArch64 的 movz/movk 绝对地址序列。
fn patch_aarch64_abs64(
  code : Array[Byte],
  offset : Int,
  target : UInt64,
  writer : String,
) -> Unit {
  if offset < 0 || offset + 16 > code.length() {
    abort(writer + "：AArch64 绝对地址修正偏移越界。")
  }
  for i in 0..<4 {
    let pos = offset + i * 4
    let instr = get_u32(code, pos)
    let chunk = ((target >> (16 * i)) & 0xFFFFUL).to_int()
    let patched = (instr & (0xFFFF << 5).lnot()) | (chunk << 5)
    put_u32(code, pos, patched)
  }
}

/// 按重定位种类回填代码区字段。
fn apply_fixup_to_code(
  code : Array[Byte],
  fixup : @backend.Fixup,
  target_base : UInt64,
  field_base_vaddr : UInt64,
  is_aarch64 : Bool,
  writer : String,
) -> Unit {
  let target = target_base + fixup.addend.to_int64().reinterpret_as_uint64()
  match fixup.kind {
    @backend.FAbs64 =>
      if is_aarch64 {
        patch_aarch64_abs64(code, fixup.offset, target, writer)
      } else {
        if fixup.offset < 0 || fixup.offset + 8 > code.length() {
          abort(writer + "：八字节修正偏移越界。")
        }
        put_u64(code, fixup.offset, target)
      }
    @backend.FRel32 => {
      if fixup.offset < 0 || fixup.offset + 4 > code.length() {
        abort(writer + "：四字节修正偏移越界。")
      }
      let field_addr = field_base_vaddr + fixup.offset.to_int64().reinterpret_as_uint64()
      let rel = target.reinterpret_as_int64() - (field_addr + 4UL).reinterpret_as_int64()
      put_u32(code, fixup.offset, rel.to_int())
    }
  }
}
