"""Linux x86_64 实跑与 AArch64 ELF 结构验证。"""

from __future__ import annotations

import shlex
from functools import partial
from pathlib import Path

from 辅助 import (
    Reporter,
    WorkDir,
    并发执行,
    build_project,
    decode,
    make_project,
    resolve_sun,
    run_wsl,
    wsl_available,
    wsl_path,
    wsl_readelf,
    wsl_shell,
)

FIXTURE = Path(__file__).resolve().parents[1] / "驱动" / "用例" / "字符串输出" / "主程序.sun"


def _x86_case(reporter, *, sun: Path, work: Path) -> None:
    """构建示例并在 Linux x86_64 目标上验证执行。"""
    x86_project = make_project(work / "linux-x86_64", FIXTURE, package_name="交叉验证")
    built_x86, x86_artifacts = build_project(sun, x86_project, "linux-x86_64")
    if built_x86.returncode != 0 or not x86_artifacts:
        reporter.fail("Linux x86_64 构建", f"退出码={built_x86.returncode} 产物数={len(x86_artifacts)}")
        return
    reporter.ok("Linux x86_64 构建")
    if not wsl_available():
        reporter.fail("Linux x86_64 运行", "环境缺少 wsl.exe")
        return
    ran = run_wsl(x86_artifacts[0], timeout=60)
    reporter.check(
        ran.returncode == 0
        and decode(ran.stdout) == "你好，世界！\n"
        and decode(ran.stderr) == "",
        "Linux x86_64 运行",
        f"退出码={ran.returncode} 输出={decode(ran.stdout)!r} 标准错误={decode(ran.stderr)!r}",
    )


def _arm_case(reporter, *, sun: Path, work: Path) -> str:
    """构建 AArch64 示例并验证 ELF 结构与 QEMU 执行；返回环境缺失提示。"""
    arm_project = make_project(work / "linux-aarch64", FIXTURE, package_name="交叉验证")
    built_arm, arm_artifacts = build_project(sun, arm_project, "linux-aarch64")
    if built_arm.returncode != 0 or not arm_artifacts:
        reporter.fail("AArch64 构建", f"退出码={built_arm.returncode} 产物数={len(arm_artifacts)}")
        return ""
    reporter.ok("AArch64 构建")
    if not wsl_available():
        reporter.fail("AArch64 结构校验", "环境缺少 wsl.exe")
        return ""
    header = wsl_readelf("-h", arm_artifacts[0])
    programs = wsl_readelf("-l", arm_artifacts[0])
    header_text = decode(header.stdout) + decode(header.stderr)
    programs_text = decode(programs.stdout) + decode(programs.stderr)
    reporter.check(
        header.returncode == 0
        and programs.returncode == 0
        and "Class:" in header_text
        and "ELF64" in header_text
        and "Type:" in header_text
        and "EXEC" in header_text
        and "Machine:" in header_text
        and "AArch64" in header_text
        and "INTERP" not in programs_text,
        "AArch64 ELF 结构",
        f"readelf 头={header_text[:500]!r} 程序头={programs_text[:500]!r}",
    )
    qemu = wsl_shell("command -v qemu-aarch64")
    if qemu.returncode != 0:
        return "[环境缺失] 未找到 qemu-aarch64，跳过 AArch64 执行验证。"
    arm_wsl = shlex.quote(wsl_path(arm_artifacts[0]))
    ran = wsl_shell(f"chmod +x {arm_wsl} && qemu-aarch64 {arm_wsl}", timeout=60)
    reporter.check(
        ran.returncode == 0 and decode(ran.stdout) == "你好，世界！\n" and decode(ran.stderr) == "",
        "AArch64 执行",
        f"退出码={ran.returncode} 输出={decode(ran.stdout)!r} 标准错误={decode(ran.stderr)!r}",
    )
    return ""


def main() -> int:
    sun = resolve_sun()
    reporter = Reporter("交叉验证")
    with WorkDir("cross") as work:
        tasks = [
            partial(_x86_case, sun=sun, work=work),
            partial(_arm_case, sun=sun, work=work),
        ]
        missing = [
            message for message in 并发执行(reporter, tasks) if message
        ]
        for message in missing:
            print(message)
    return reporter.finish()


if __name__ == "__main__":
    raise SystemExit(main())
