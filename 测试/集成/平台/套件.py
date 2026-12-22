#!/usr/bin/env python3
"""平台适配层行为测试矩阵（Windows x86_64 本机与 Linux x86_64 WSL）。

覆盖标准输出、内存申请/释放（对象分配压力）、退出码，并检查：
- Windows PE32+ 仅导入系统 DLL，不导入任何 C 运行时；
- Linux ELF64 为静态 ET_EXEC，不含 PT_INTERP 与动态依赖。

系统工具：`LLVM_READOBJ` 可覆盖 llvm-readobj 路径；WSL 内使用 readelf。
构建产物位于 `测试/target/sunlot-tests/platform/`，结束前清理。
"""

from __future__ import annotations

import os
import shlex
import shutil
import sys
from pathlib import Path

from 辅助 import (  # noqa: E402
    selected_targets,
    repo_root,
    Reporter,
    WorkDir,
    build_project,
    decode,
    make_project,
    parse_diagnostics,
    resolve_sun,
    run_cmd,
    run_wsl,
    wsl_available,
    wsl_path,
)

HERE = Path(__file__).resolve().parent
CASES = [
    ("标准输出", repo_root() / "运行库" / "测试" / "标准输出_test.sun", "平台输出测试\n第二行\n", 0),
    ("内存分配", repo_root() / "运行库" / "测试" / "内存分配_test.sun", "平台内存完成\n", 0),
    ("退出", repo_root() / "运行库" / "测试" / "平台退出_test.sun", "平台退出测试\n", 7),
]


def detail_of(completed) -> str:
    diags = parse_diagnostics(completed)
    text = decode(completed.stderr + completed.stdout).strip()
    return f"退出码={completed.returncode} 诊断={diags[:1]} 输出={text[:200]!r}"


def find_llvm_readobj() -> Path | None:
    override = os.environ.get("LLVM_READOBJ")
    if override:
        path = Path(override)
        return path if path.is_file() else None
    found = shutil.which("llvm-readobj")
    if found:
        return Path(found)
    for candidate in (
        Path("C:/Program Files/LLVM/bin/llvm-readobj.exe"),
        Path("C:/Program Files/LLVM/bin/llvm-readobj"),
    ):
        if candidate.is_file():
            return candidate
    return None


def wsl_readelf(args: str, path: Path):
    wsl = shutil.which("wsl.exe") or shutil.which("wsl")
    if not wsl:
        raise RuntimeError("环境缺少 wsl.exe")
    command = "readelf " + args + " " + shlex.quote(wsl_path(path))
    return run_cmd([wsl, "-e", "bash", "-lc", command])


def main() -> int:
    try:
        sun = resolve_sun()
    except RuntimeError as exc:
        print(str(exc), file=sys.stderr)
        return 2
    reporter = Reporter("平台适配层行为矩阵")
    readobj = find_llvm_readobj()
    with WorkDir("platform") as work:
        for index, (name, source, expected_stdout, expected_exit) in enumerate(CASES):
            for target, use_wsl in selected_targets(
                (("windows-x86_64", False), ("linux-x86_64", True))
            ):
                project = make_project(
                    work / f"{index}_{target.split('-')[0]}",
                    source,
                    package_name="平台用例",
                )
                compiled, artifacts = build_project(sun, project, target)
                if compiled.returncode != 0 or not artifacts:
                    reporter.fail(
                        f"{name} {target} 编译",
                        f"期望生成产物；实际 {detail_of(compiled)} 产物数={len(artifacts)}",
                    )
                    continue
                exe = artifacts[0]
                reporter.ok(f"{name} {target} 编译")
                if use_wsl and not wsl_available():
                    reporter.fail(f"{name} {target} 运行", "环境缺少 wsl.exe")
                    continue
                ran = run_wsl(exe, timeout=90) if use_wsl else run_cmd([exe], timeout=90)
                stdout = decode(ran.stdout)
                stderr = decode(ran.stderr)
                reporter.check(
                    ran.returncode == expected_exit
                    and stdout == expected_stdout
                    and stderr == "",
                    f"{name} {target} 运行",
                    (
                        f"期望退出码={expected_exit} 输出={expected_stdout!r} 标准错误=''；"
                        f"实际退出码={ran.returncode} 输出={stdout!r} 标准错误={stderr!r}"
                    ),
                )
                if target == "windows-x86_64":
                    if readobj is None:
                        reporter.fail(
                            f"{name} PE 导入表检查",
                            "环境缺少 llvm-readobj；请设置 LLVM_READOBJ 或安装 LLVM。",
                        )
                    else:
                        imports = run_cmd([readobj, "--coff-imports", exe])
                        text = decode(imports.stdout) + decode(imports.stderr)
                        forbidden = [
                            item
                            for item in (
                                "msvcrt",
                                "ucrtbase",
                                "vcruntime",
                                "api-ms-win",
                                "libc",
                            )
                            if item in text.lower()
                        ]
                        has_kernel = "kernel32.dll" in text.lower()
                        reporter.check(
                            imports.returncode == 0 and has_kernel and not forbidden,
                            f"{name} PE 导入表检查",
                            (
                                "期望仅导入系统 DLL（含 kernel32.dll）且不含 C 运行时；"
                                f"实际退出码={imports.returncode} 禁止项={forbidden} 输出={text[:400]!r}"
                            ),
                        )
                else:
                    header = wsl_readelf("-h", exe)
                    segments = wsl_readelf("-l", exe)
                    dynamic = wsl_readelf("-d", exe)
                    header_text = decode(header.stdout) + decode(header.stderr)
                    segments_text = decode(segments.stdout) + decode(segments.stderr)
                    dynamic_text = decode(dynamic.stdout) + decode(dynamic.stderr)
                    ok_elf = (
                        header.returncode == 0
                        and segments.returncode == 0
                        and "ELF64" in header_text
                        and "EXEC" in header_text
                        and "INTERP" not in segments_text
                        and "NEEDED" not in dynamic_text
                    )
                    reporter.check(
                        ok_elf,
                        f"{name} ELF 静态结构检查",
                        (
                            "期望 ELF64 ET_EXEC、无 PT_INTERP、无 NEEDED 动态依赖；"
                            f"实际 readelf -h={header_text[:200]!r} "
                            f"readelf -l 含 INTERP={'INTERP' in segments_text} "
                            f"readelf -d 含 NEEDED={'NEEDED' in dynamic_text}"
                        ),
                    )
    return reporter.finish()


if __name__ == "__main__":
    raise SystemExit(main())
