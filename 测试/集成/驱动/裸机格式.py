"""裸机 ELF64 映像结构校验辅助。"""

from __future__ import annotations

from pathlib import Path

def u16le(data: bytes, off: int) -> int:
    return int.from_bytes(data[off:off + 2], "little")


def u32le(data: bytes, off: int) -> int:
    return int.from_bytes(data[off:off + 4], "little")


def u64le(data: bytes, off: int) -> int:
    return int.from_bytes(data[off:off + 8], "little")


def verify_baremetal_elf(path: Path, is_aarch64: bool) -> list[str]:
    errors: list[str] = []
    data = path.read_bytes()
    if len(data) < 64:
        return ["裸机 ELF 头不足 64 字节"]
    if len(data) > 31 * 1024 * 1024:
        errors.append("裸机映像超过 31 MiB")
    if data[0:4] != b"\x7fELF":
        errors.append("裸机 ELF 魔数错误")
    if data[4] != 2 or data[5] != 1:
        errors.append("裸机 ELF 须为 ELF64 小端")
    if u16le(data, 16) != 2:
        errors.append("裸机 ELF 类型须为 ET_EXEC")
    expected_machine = 183 if is_aarch64 else 62
    if u16le(data, 18) != expected_machine:
        errors.append("裸机 ELF 机器类型错误")
    base = 0x40100000 if is_aarch64 else 0x100000
    heap_start = 0x42000000 if is_aarch64 else 0x2000000
    heap_end = 0x46000000 if is_aarch64 else 0x6000000
    stack_bottom = 0x47F00000 if is_aarch64 else 0x7F00000
    stack_top = 0x48000000 if is_aarch64 else 0x8000000
    if u64le(data, 24) != base:
        errors.append("裸机 ELF 入口地址不等于加载基址")
    phoff = u64le(data, 32)
    shoff = u64le(data, 40)
    phentsize = u16le(data, 54)
    phnum = u16le(data, 56)
    shentsize = u16le(data, 58)
    shnum = u16le(data, 60)
    shstrndx = u16le(data, 62)
    if phoff != 64 or phentsize != 56 or phnum == 0:
        errors.append("裸机程序头表位置或项大小错误")
    if shoff == 0 or shentsize != 64 or shnum == 0 or shstrndx >= shnum:
        errors.append("裸机节头表位置/项大小/节名表索引错误")
        return errors
    saw_exec_at_base = False
    note_ranges: list[tuple[int, int]] = []
    for i in range(phnum):
        ph = phoff + i * phentsize
        p_type = u32le(data, ph)
        p_flags = u32le(data, ph + 4)
        p_offset = u64le(data, ph + 8)
        p_vaddr = u64le(data, ph + 16)
        p_filesz = u64le(data, ph + 32)
        p_memsz = u64le(data, ph + 40)
        if p_type == 3:
            errors.append("裸机映像包含 PT_INTERP")
        if p_type == 2:
            errors.append("裸机映像包含 PT_DYNAMIC")
        if p_type == 1:
            if p_filesz > p_memsz:
                errors.append("裸机 PT_LOAD filesz 大于 memsz")
            if p_offset + p_filesz > len(data):
                errors.append("裸机 PT_LOAD 文件范围越界")
            if (p_flags & 1) and p_vaddr <= base < p_vaddr + p_memsz and p_vaddr == base:
                saw_exec_at_base = True
            if (p_flags & 3) == 3:
                errors.append("裸机 PT_LOAD 可写且可执行")
        if p_type == 4 and p_offset + p_filesz <= len(data):
            note_ranges.append((p_offset, p_filesz))
    if not saw_exec_at_base:
        errors.append("裸机可执行加载段未从加载基址开始")
    # 节头与名称。
    shstr_hdr = shoff + shstrndx * shentsize
    str_off = u64le(data, shstr_hdr + 24)
    str_size = u64le(data, shstr_hdr + 32)
    if str_off + str_size > len(data):
        errors.append("裸机节名表越界")
        return errors
    def cstr(off: int) -> str:
        end = data.find(b"\x00", off)
        if end < 0 or end - off > 255:
            return ""
        return data[off:end].decode("utf-8", "replace")
    sections: dict[str, tuple[int, int, int, int, int]] = {}
    for i in range(shnum):
        sh = shoff + i * shentsize
        name = cstr(str_off + u32le(data, sh))
        sh_type = u32le(data, sh + 4)
        flags = u64le(data, sh + 8)
        addr = u64le(data, sh + 16)
        off = u64le(data, sh + 24)
        size = u64le(data, sh + 32)
        if name:
            sections[name] = (sh_type, flags, addr, off, size)
        if name in (".dynamic", ".dynsym", ".dynstr", ".interp"):
            errors.append(f"裸机映像不应包含动态节 {name}")
        if sh_type != 8 and off + size > len(data):
            errors.append(f"裸机节 {name} 文件范围越界")
        if (flags & 4) and (flags & 1):
            errors.append(f"裸机节 {name} 可写且可执行")
        if name in (".note", ".note.xen") and sh_type != 8 and off + size <= len(data):
            note_ranges.append((off, size))
    for needed in (".text.boot", ".text", ".rodata", ".data", ".bss"):
        if needed not in sections:
            errors.append(f"裸机缺失必需节 {needed}")
    if ".text.boot" in sections:
        sh_type, flags, addr, off, size = sections[".text.boot"]
        if addr != base:
            errors.append("裸机 .text.boot 地址不等于加载基址")
        if (flags & 6) != 6 or (flags & 1):
            errors.append("裸机 .text.boot 权限应为可读可执行且不可写")
        if not (base <= u64le(data, 24) < base + size):
            errors.append("裸机入口不在 .text.boot 内")
    if ".text" in sections:
        _, flags, addr, _, size = sections[".text"]
        if (flags & 6) != 6 or (flags & 1):
            errors.append("裸机 .text 权限应为可读可执行且不可写")
        if not (base <= addr and addr + size <= heap_start):
            errors.append("裸机 .text 超出映像区")
    if ".rodata" in sections:
        _, flags, addr, _, size = sections[".rodata"]
        if (flags & 2) == 0 or (flags & 5):
            errors.append("裸机 .rodata 权限应为只读不可执行")
        if not (base <= addr and addr + size <= heap_start):
            errors.append("裸机 .rodata 超出映像区")
    if ".data" in sections:
        _, flags, addr, _, size = sections[".data"]
        if (flags & 3) != 3 or (flags & 4):
            errors.append("裸机 .data 权限应为可读写不可执行")
        if not (base <= addr and addr + size <= heap_start):
            errors.append("裸机 .data 超出映像区")
    if ".bss" in sections:
        sh_type, flags, addr, _, size = sections[".bss"]
        if sh_type != 8:
            errors.append("裸机 .bss 应为 SHT_NOBITS")
        if (flags & 3) != 3 or (flags & 4):
            errors.append("裸机 .bss 权限应为可读写不可执行")
        if size <= 0 or not (base <= addr and addr + size <= heap_start):
            errors.append("裸机 .bss 范围错误")
    # 符号表。
    symbols: dict[str, int] = {}
    found_symtab = False
    for i in range(shnum):
        sh = shoff + i * shentsize
        if u32le(data, sh + 4) != 2:
            continue
        found_symtab = True
        sym_off = u64le(data, sh + 24)
        sym_size = u64le(data, sh + 32)
        link = u32le(data, sh + 40)
        entsize = u64le(data, sh + 56)
        if link >= shnum or entsize != 24 or sym_off + sym_size > len(data):
            errors.append("裸机符号表结构非法")
            continue
        str_sh = shoff + link * shentsize
        s_off = u64le(data, str_sh + 24)
        for s in range(sym_size // 24):
            entry = sym_off + s * 24
            name_idx = u32le(data, entry)
            value = u64le(data, entry + 8)
            if name_idx > 0 and s_off + name_idx < len(data):
                name = cstr(s_off + name_idx)
                if name:
                    symbols[name] = value
    if not found_symtab:
        errors.append("裸机缺少 .symtab 符号表")
    required_symbols = [
        "__image_start", "__text_start", "__text_end", "__rodata_start",
        "__rodata_end", "__data_start", "__data_end", "__bss_start", "__bss_end",
        "__stack_bottom", "__stack_top", "__heap_start", "__heap_end",
    ]
    for name in required_symbols:
        if name not in symbols:
            errors.append(f"裸机缺少链接符号 {name}")
    for name, expected in (
        ("__image_start", base),
        ("__stack_top", stack_top),
        ("__stack_bottom", stack_bottom),
        ("__heap_start", heap_start),
        ("__heap_end", heap_end),
    ):
        if name in symbols and symbols[name] != expected:
            errors.append(f"裸机链接符号 {name} 值错误")
    if "__bss_start" in symbols and "__bss_end" in symbols:
        if not (symbols["__bss_start"] < symbols["__bss_end"]):
            errors.append("裸机 __bss_start 应小于 __bss_end")
    if not is_aarch64:
        pvh_ok = False
        for start, size in note_ranges:
            pos = 0
            while pos + 12 <= size:
                namesz = u32le(data, start + pos)
                descsz = u32le(data, start + pos + 4)
                kind = u32le(data, start + pos + 8)
                if namesz > 64 or descsz > 1024:
                    break
                name_at = start + pos + 12
                name_padded = ((namesz + 3) // 4) * 4
                desc_at = name_at + name_padded
                desc_padded = ((descsz + 3) // 4) * 4
                if desc_at + desc_padded > start + size:
                    break
                if (
                    namesz >= 4
                    and data[name_at:name_at + 4] == b"Xen\x00"
                    and kind == 18
                    and descsz == 4
                    and u32le(data, desc_at) == base
                ):
                    pvh_ok = True
                pos = (desc_at + desc_padded) - start
        if not pvh_ok:
            errors.append("裸机 x86_64 缺少 Xen PVH 启动 note")
    return errors
