"""裸机目标编译、结构校验与 QEMU 运行验证（一体化 `sun` CLI）。"""

from __future__ import annotations

import shlex
import shutil
import subprocess
import sys
from pathlib import Path

from 辅助 import (  # noqa: E402
    Reporter,
    build_project,
    decode,
    make_project,
    run_cmd,
    wsl_available,
    wsl_path,
)
from .裸机格式 import verify_baremetal_elf  # noqa: E402
from .基础用例 import FIXTURES, short_error  # noqa: E402


def wsl_command_exists(name: str) -> bool:
    wsl = shutil.which("wsl.exe") or shutil.which("wsl")
    if not wsl:
        return False
    completed = run_cmd([wsl, "-e", "bash", "-lc", f"command -v {name}"])
    return completed.returncode == 0


def test_bare_metal(reporter: Reporter, sun: Path, work: Path) -> None:
    source = FIXTURES / "字符串输出" / "主程序.sun"
    for target, is_aarch64, qemu_name, expected_qemu_exit in (
        ("bare-metal-x86_64", False, "qemu-system-x86_64", 1),
        ("bare-metal-aarch64", True, "qemu-system-aarch64", 0),
    ):
        project = make_project(
            work / f"bare_{target}",
            source,
            package_name="裸机用例",
        )
        compiled, artifacts = build_project(sun, project, target)
        if compiled.returncode != 0 or not artifacts:
            reporter.fail(
                f"裸机 {target} 构建 .elf",
                f"期望生成 .elf 产物；实际 {short_error(compiled)} 产物数={len(artifacts)}",
            )
            continue
        elf = artifacts[0]
        reporter.ok(f"裸机 {target} 构建 .elf")
        errors = verify_baremetal_elf(elf, is_aarch64)
        reporter.check(
            not errors,
            f"裸机 {target} 结构校验",
            "结构校验失败：" + "；".join(errors),
        )
        if not wsl_available() or not wsl_command_exists(qemu_name):
            print(
                f"[环境缺失] {target}：未找到 wsl.exe 或 {qemu_name}，"
                "无法在 QEMU 参考平台运行；已完成结构校验。"
            )
            continue
        wsl = shutil.which("wsl.exe") or shutil.which("wsl")
        work_wsl = wsl_path(work)
        elf_wsl = wsl_path(elf)
        if target == "bare-metal-x86_64":
            command = (
                "cd " + shlex.quote(work_wsl) + " && qemu-system-x86_64 -M q35 -m 128M "
                "-nographic -serial mon:stdio -kernel " + shlex.quote(elf_wsl) +
                " -device isa-debug-exit,iobase=0x501,iosize=0x04"
            )
        else:
            command = (
                "cd " + shlex.quote(work_wsl) + " && qemu-system-aarch64 -M virt "
                "-cpu cortex-a57 -m 128M -nographic -serial mon:stdio "
                "-semihosting-config enable=on,target=native -kernel " + shlex.quote(elf_wsl)
            )
        try:
            ran = subprocess.run(
                [wsl, "-e", "bash", "-lc", command],
                capture_output=True,
                timeout=60,
            )
            out = decode(ran.stdout)
            err = decode(ran.stderr)
            reporter.check(
                "你好，世界！" in out and ran.returncode == expected_qemu_exit,
                f"裸机 {target} QEMU 运行（{qemu_name}）",
                (
                    f"期望串口输出包含“你好，世界！”且 QEMU 退出码={expected_qemu_exit}；"
                    f"实际退出码={ran.returncode} 标准输出={out[:300]!r} 标准错误={err[:300]!r}"
                ),
            )
        except Exception as exc:  # noqa: BLE001
            reporter.fail(
                f"裸机 {target} QEMU 运行（{qemu_name}）",
                f"QEMU 执行异常：{exc}",
            )
