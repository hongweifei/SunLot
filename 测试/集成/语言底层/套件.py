#!/usr/bin/env python3
"""语言底层集成套件：显式宽度内存读写、内存屏障与端口目标能力诊断。

覆盖:
- Linux x86_64 构建并执行内存读取测试样例，校验真实读写值与内存屏障共存;
- 内存屏障在 x86_64 与 AArch64 均编译通过;
- 端口内建在 x86_64 目标构建通过,AArch64 目标给出目标能力诊断。
"""

from __future__ import annotations

import shutil
import sys
from functools import partial
from pathlib import Path

from 辅助 import (
    Reporter,
    并发执行,
    WorkDir,
    decode,
    detail_of,
    parse_diagnostics,
    resolve_sun,
    run_cmd,
    run_wsl,
    wsl_available,
)

HERE = Path(__file__).resolve().parent
FIXTURES = HERE / "用例"


def _copy_fixture(work: Path, label: str, fixture: str) -> Path:
    project = work / label
    if project.exists():
        shutil.rmtree(project)
    shutil.copytree(FIXTURES / fixture, project)
    for stale in ("_build", "sun.lock"):
        target = project / stale
        if target.is_dir():
            shutil.rmtree(target)
        elif target.is_file():
            target.unlink()
    return project


def _build(sun: Path, project: Path, target: str) -> tuple:
    completed = run_cmd(
        [sun, "build", "--backend", "原生", "--target", target],
        cwd=project,
        timeout=180,
    )
    return completed


def _artifact(project: Path, target: str, name: str) -> Path:
    exe = "exe" if target.startswith("windows-") else ""
    base = project / "_build" / target / "debug" / "bin" / name
    return base.with_suffix(".exe") if exe else base


def _memory_read(reporter: Reporter, sun: Path, work: Path) -> None:
    project = _copy_fixture(work, "内存读取", "内存读取")
    built = _build(sun, project, "linux-x86_64")
    if built.returncode != 0:
        reporter.fail("内存读取 linux-x86_64 构建", detail_of(built))
        return
    reporter.ok("内存读取 linux-x86_64 构建")
    exe = _artifact(project, "linux-x86_64", "内存读取")
    if not exe.is_file():
        reporter.fail("内存读取产物", f"未找到 {exe}")
        return
    if not wsl_available():
        reporter.fail("内存读取运行", "环境缺少 wsl.exe")
        return
    ran = run_wsl(exe, timeout=60)
    output = decode(ran.stdout).strip()
    reporter.check(
        ran.returncode == 0 and output == "656534",
        "内存读取运行",
        f"期望输出=656534 退出码=0；实际输出={output!r} 退出码={ran.returncode}",
    )


def _barrier_targets(reporter: Reporter, sun: Path, work: Path) -> None:
    for target in ("linux-x86_64", "linux-aarch64"):
        project = _copy_fixture(work, "内存屏障-" + target, "内存读取")
        built = _build(sun, project, target)
        reporter.check(
            built.returncode == 0,
            "内存屏障 " + target + " 构建",
            detail_of(built),
        )


def _port_matrix(reporter: Reporter, sun: Path, work: Path) -> None:
    for target, should_fail in (("linux-x86_64", False), ("linux-aarch64", True)):
        project = _copy_fixture(work, "端口-" + target, "端口诊断")
        built = _build(sun, project, target)
        diagnostics = parse_diagnostics(built)
        message = ";".join(str(item.get("message", "")) for item in diagnostics)
        if should_fail:
            reporter.check(
                built.returncode != 0 and "端口访问只支持 x86 架构" in message,
                "端口 " + target + " 目标能力诊断",
                f"期望失败并给出端口能力诊断；实际 {detail_of(built)}",
            )
        else:
            reporter.check(
                built.returncode == 0,
                "端口 " + target + " 构建",
                detail_of(built),
            )


def main() -> int:
    try:
        sun = resolve_sun()
    except RuntimeError as exc:
        print(str(exc), file=sys.stderr)
        return 2
    reporter = Reporter("语言底层原语矩阵")
    with WorkDir("语言底层") as work:
        tasks = [
            partial(_memory_read, sun=sun, work=work),
            partial(_barrier_targets, sun=sun, work=work),
            partial(_port_matrix, sun=sun, work=work),
        ]
        并发执行(reporter, tasks)
    return reporter.finish()


if __name__ == "__main__":
    raise SystemExit(main())
