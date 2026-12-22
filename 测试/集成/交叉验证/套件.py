"""Linux x86_64 实跑与 AArch64 ELF 结构验证。"""

from __future__ import annotations

import shlex
import shutil
from pathlib import Path

from 辅助 import (
    Reporter,
    WorkDir,
    build_project,
    decode,
    make_project,
    resolve_sun,
    run_cmd,
    run_wsl,
    wsl_available,
    wsl_path,
)

FIXTURE = Path(__file__).resolve().parents[1] / "驱动" / "用例" / "字符串输出" / "主程序.sun"


def readelf(args: str, path: Path):
    wsl = shutil.which("wsl.exe") or shutil.which("wsl")
    if not wsl:
        raise RuntimeError("环境缺少 wsl.exe")
    command = "readelf " + args + " " + shlex.quote(wsl_path(path))
    return run_cmd([wsl, "-e", "bash", "-lc", command])


def _run(reporter: Reporter, sun: Path, work: Path) -> None:
    """构建示例并在 Linux 目标上验证执行与 ELF 结构。"""
    x86_project = make_project(work / "linux-x86_64", FIXTURE, package_name="交叉验证")
    built_x86, x86_artifacts = build_project(sun, x86_project, "linux-x86_64")
    if built_x86.returncode != 0 or not x86_artifacts:
        reporter.fail("Linux x86_64 构建", f"退出码={built_x86.returncode} 产物数={len(x86_artifacts)}")
    else:
        reporter.ok("Linux x86_64 构建")
        if not wsl_available():
            reporter.fail("Linux x86_64 运行", "环境缺少 wsl.exe")
        else:
            ran = run_wsl(x86_artifacts[0], timeout=60)
            reporter.check(
                ran.returncode == 0
                and decode(ran.stdout) == "你好，世界！\n"
                and decode(ran.stderr) == "",
                "Linux x86_64 运行",
                f"退出码={ran.returncode} 输出={decode(ran.stdout)!r} 标准错误={decode(ran.stderr)!r}",
            )

    arm_project = make_project(work / "linux-aarch64", FIXTURE, package_name="交叉验证")
    built_arm, arm_artifacts = build_project(sun, arm_project, "linux-aarch64")
    if built_arm.returncode != 0 or not arm_artifacts:
        reporter.fail("AArch64 构建", f"退出码={built_arm.returncode} 产物数={len(arm_artifacts)}")
        return
    reporter.ok("AArch64 构建")
    if not wsl_available():
        reporter.fail("AArch64 结构校验", "环境缺少 wsl.exe")
        return
    header = readelf("-h", arm_artifacts[0])
    programs = readelf("-l", arm_artifacts[0])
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
    qemu = run_cmd(["wsl.exe", "-e", "bash", "-lc", "command -v qemu-aarch64"])
    if qemu.returncode != 0:
        print("[环境缺失] 未找到 qemu-aarch64，跳过 AArch64 执行验证。")
        return
    ran = run_cmd(
        ["wsl.exe", "-e", "bash", "-lc", f"chmod +x {shlex.quote(wsl_path(arm_artifacts[0]))} && qemu-aarch64 {shlex.quote(wsl_path(arm_artifacts[0]))}"],
        timeout=60,
    )
    reporter.check(
        ran.returncode == 0 and decode(ran.stdout) == "你好，世界！\n" and decode(ran.stderr) == "",
        "AArch64 执行",
        f"退出码={ran.returncode} 输出={decode(ran.stdout)!r} 标准错误={decode(ran.stderr)!r}",
    )


def main() -> int:
    sun = resolve_sun()
    reporter = Reporter("交叉验证")
    with WorkDir("cross") as work:
        _run(reporter, sun, work)
    return reporter.finish()


if __name__ == "__main__":
    raise SystemExit(main())
