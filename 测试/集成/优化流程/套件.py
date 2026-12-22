#!/usr/bin/env python3
"""优化不变量端到端对照：同一程序在默认配置档与 `--profile release` 下运行结果一致。

对每个夹具：
- 使用一体化 `sun build` 构建默认（调试）与 `--profile release` 产物，本机运行比较输出、错误与退出码；
- 再以 `--profile release` 构建一次，比较字节一致性（重复优化确定性）；
- 构建 `linux-x86_64` 默认/`--profile release` 产物并在 WSL 运行比较；
- 对照期望输出（含清理顺序与错误路径）。
构建产物位于 `测试/target/sunlot-tests/optimize/`，结束前清理。
"""

from __future__ import annotations

import sys
from pathlib import Path

from 辅助 import (  # noqa: E402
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
)

HERE = Path(__file__).resolve().parent
CASES = [
    ("整数控制流", HERE / "用例" / "整数控制流.sun", "正确\n", 0),
    ("清理顺序", HERE / "用例" / "清理顺序.sun", "清理1\n循环2\n清理2\n", 0),
    ("错误路径", HERE / "用例" / "错误路径.sun", "除数为零\n", 0),
    ("退出码", HERE / "用例" / "退出码.sun", "退出测试\n", 7),
    ("循环继续", HERE / "用例" / "循环继续.sun", "开始\n1\n3\n", 0),
]


def detail_of(completed) -> str:
    diags = parse_diagnostics(completed)
    text = decode(completed.stderr + completed.stdout).strip()
    return f"退出码={completed.returncode} 诊断={diags[:1]} 输出={text[:200]!r}"


def make_build(
    sun,
    work,
    source,
    target,
    profile: str,
    suffix: str,
):
    project = make_project(
        work / (source.stem + "_" + target.split("-")[0] + suffix),
        source,
        package_name="优化用例",
    )
    completed, artifacts = build_project(
        sun, project, target, profile=profile
    )
    return completed, artifacts


def main() -> int:
    try:
        sun = resolve_sun()
    except RuntimeError as exc:
        print(str(exc), file=sys.stderr)
        return 2
    reporter = Reporter("优化不变量对照")
    with WorkDir("optimize") as work:
        for name, source, expected_stdout, expected_exit in CASES:
            # Windows 目标：默认/Release 构建并运行。
            comp0, art0 = make_build(sun, work, source, "windows-x86_64", "debug", "_debug")
            if comp0.returncode != 0 or not art0:
                reporter.fail(
                    f"{name} windows-x86_64 默认构建",
                    f"期望生成产物；实际 {detail_of(comp0)}",
                )
                continue
            comp3, art3 = make_build(sun, work, source, "windows-x86_64", "release", "_release")
            if comp3.returncode != 0 or not art3:
                reporter.fail(
                    f"{name} windows-x86_64 --profile release 构建",
                    f"期望生成产物；实际 {detail_of(comp3)}",
                )
                continue
            comp3b, art3b = make_build(
                sun, work, source, "windows-x86_64", "release", "_release_b"
            )
            reporter.check(
                comp3b.returncode == 0
                and bool(art3b)
                and art3b[0].read_bytes() == art3[0].read_bytes(),
                f"{name} 重复 --profile release 构建字节一致",
                "期望两次 --profile release 构建产物逐字节一致",
            )
            run0 = run_cmd([art0[0]], timeout=60)
            run3 = run_cmd([art3[0]], timeout=60)
            out0, out3 = decode(run0.stdout), decode(run3.stdout)
            err0, err3 = decode(run0.stderr), decode(run3.stderr)
            reporter.check(
                run0.returncode == run3.returncode == expected_exit
                and out0 == out3 == expected_stdout
                and err0 == err3 == "",
                f"{name} windows-x86_64 默认/--profile release 运行一致",
                (
                    f"期望输出={expected_stdout!r} 退出码={expected_exit}；"
                    f"实际默认输={out0!r} 退出码={run0.returncode} 标准错误={err0!r}；"
                    f"--profile release 输出={out3!r} 退出码={run3.returncode} 标准错误={err3!r}"
                ),
            )
            if not wsl_available():
                reporter.fail(f"{name} linux-x86_64 运行", "环境缺少 wsl.exe")
                continue
            lcomp0, lart0 = make_build(
                sun, work, source, "linux-x86_64", "debug", "_linux_debug"
            )
            lcomp3, lart3 = make_build(
                sun, work, source, "linux-x86_64", "release", "_linux_release"
            )
            if (
                lcomp0.returncode != 0
                or lcomp3.returncode != 0
                or not lart0
                or not lart3
            ):
                reporter.fail(
                    f"{name} linux-x86_64 构建",
                    f"默认: {detail_of(lcomp0)}；--profile release: {detail_of(lcomp3)}",
                )
                continue
            lrun0 = run_wsl(lart0[0], timeout=60)
            lrun3 = run_wsl(lart3[0], timeout=60)
            lout0, lout3 = decode(lrun0.stdout), decode(lrun3.stdout)
            lerr0, lerr3 = decode(lrun0.stderr), decode(lrun3.stderr)
            reporter.check(
                lrun0.returncode == lrun3.returncode == expected_exit
                and lout0 == lout3 == expected_stdout
                and lerr0 == lerr3 == "",
                f"{name} linux-x86_64 默认/--profile release WSL 运行一致",
                (
                    f"期望输出={expected_stdout!r} 退出码={expected_exit}；"
                    f"实际默认输出={lout0!r} 退出码={lrun0.returncode} 标准错误={lerr0!r}；"
                    f"--profile release 输出={lout3!r} 退出码={lrun3.returncode} 标准错误={lerr3!r}"
                ),
            )
    return reporter.finish()


if __name__ == "__main__":
    raise SystemExit(main())
