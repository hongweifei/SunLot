#!/usr/bin/env python3
"""运行库核心行为测试（Windows 本机与 Linux WSL）。

覆盖引用计数/对象分配压力、清理钩子逆序执行、错误值捕获、退出码与断言失败路径。
测试样例为 `_test.sun` 源文件，经一体化 `sun build` 生成两目标原生产物后运行。
环境：`SUN_BIN` 可选；构建产物位于 `测试/target/sunlot-tests/runtime/`，结束前清理。
"""

from __future__ import annotations

import sys
from functools import partial
from pathlib import Path

from 辅助 import (  # noqa: E402
    并发执行,
    selected_targets,
    repo_root,
    Reporter,
    WorkDir,
    build_project,
    decode,
    detail_of,
    make_project,
    resolve_sun,
    run_cmd,
    run_wsl,
    wsl_available,
)

HERE = Path(__file__).resolve().parent
CASES = [
    ("引用计数", repo_root() / "运行库" / "测试" / "引用计数_test.sun", "引用计数完成\n", 0, False),
    (
        "清理钩子",
        repo_root() / "运行库" / "测试" / "清理钩子_test.sun",
        "开始\n块内\n清理6\n清理5\n结束\n",
        0,
        False,
    ),
    (
        "错误处理",
        repo_root() / "运行库" / "测试" / "错误处理_test.sun",
        "E-DIV\n除数不能为零\n",
        0,
        False,
    ),
    ("退出码", repo_root() / "运行库" / "测试" / "退出码_test.sun", "退出测试\n", 7, False),
    ("断言失败", repo_root() / "运行库" / "测试" / "断言失败_test.sun", "断言前\n", 2, True),
    (
        "映射与复制",
        repo_root() / "运行库" / "测试" / "映射与复制_test.mbt",
        "true\n91\n70\n1600\n",
        0,
        False,
    ),
    (
        "长整数文本",
        repo_root() / "运行库" / "测试" / "长整数文本_test.sun",
        "9223372036854775807\n-9223372036854775808\n-9223372036854775807\n-1000\n",
        0,
        False,
    ),
]


def _run_case(
    reporter,
    *,
    sun: Path,
    work: Path,
    index: int,
    name: str,
    source: Path,
    expected_stdout: str,
    expected_exit: int,
    expect_runtime_error: bool,
    target: str,
    use_wsl: bool,
) -> None:
    project = make_project(
        work / f"{index}_{target.split('-')[0]}",
        source,
        package_name="运行库用例",
    )
    compiled, artifacts = build_project(sun, project, target)
    if compiled.returncode != 0 or not artifacts:
        reporter.fail(
            f"{name} {target} 编译",
            f"期望生成产物；实际 {detail_of(compiled)} 产物数={len(artifacts)}",
        )
        return
    reporter.ok(f"{name} {target} 编译")
    exe = artifacts[0]
    if use_wsl and not wsl_available():
        reporter.fail(f"{name} {target} 运行", "环境缺少 wsl.exe")
        return
    ran = run_wsl(exe, timeout=90) if use_wsl else run_cmd([exe], timeout=90)
    stdout = decode(ran.stdout)
    stderr = decode(ran.stderr)
    if expect_runtime_error:
        ok = (
            ran.returncode != 0
            and stdout == expected_stdout
            and len(stderr) > 0
        )
        requirement = (
            f"期望非零退出码、标准输出={expected_stdout!r} 且标准错误非空"
        )
    else:
        ok = (
            ran.returncode == expected_exit
            and stdout == expected_stdout
            and stderr == ""
        )
        requirement = (
            f"期望退出码={expected_exit} 标准输出={expected_stdout!r} 标准错误=''"
        )
    reporter.check(
        ok,
        f"{name} {target} 运行",
        f"{requirement}；实际退出码={ran.returncode} 标准输出={stdout!r} 标准错误={stderr!r}",
    )


def main() -> int:
    try:
        sun = resolve_sun()
    except RuntimeError as exc:
        print(str(exc), file=sys.stderr)
        return 2
    reporter = Reporter("运行库核心行为")
    with WorkDir("runtime") as work:
        targets = selected_targets(
            (("windows-x86_64", False), ("linux-x86_64", True))
        )
        tasks = [
            partial(
                _run_case,
                sun=sun,
                work=work,
                index=index,
                name=name,
                source=source,
                expected_stdout=expected_stdout,
                expected_exit=expected_exit,
                expect_runtime_error=expect_runtime_error,
                target=target,
                use_wsl=use_wsl,
            )
            for index, (
                name,
                source,
                expected_stdout,
                expected_exit,
                expect_runtime_error,
            ) in enumerate(CASES)
            for target, use_wsl in targets
        ]
        并发执行(reporter, tasks)
    return reporter.finish()


if __name__ == "__main__":
    raise SystemExit(main())
