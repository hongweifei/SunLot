#!/usr/bin/env python3
"""语言核心编译/运行对照套件。

覆盖中文表层的短路真值逻辑、要么异或、属于候选列表、是/不是类型判断、
文本拼接与文字追加。合法测试样例经 `sun build` 生成原生产物后运行核对标准输出；
非法测试样例要求 `sun check` 返回 SE/SL 诊断且以非零退出码结束。
构建产物位于 `测试/target/sunlot-tests/langcore/`，结束前清理。
"""

from __future__ import annotations

import sys
from functools import partial
from pathlib import Path

from 辅助 import (  # noqa: E402
    Reporter,
    并发执行,
    WorkDir,
    build_project,
    decode,
    detail_of,
    make_project,
    parse_diagnostics,
    resolve_sun,
    run_cmd,
)

HERE = Path(__file__).resolve().parent
CASES = [
    ("短路逻辑", "短路逻辑.sun", "false\ntrue\n0\nfalse\nfalse\n1\n"),
    ("要么异或", "要么异或.sun", "true\nfalse\nfalse\n"),
    ("属于候选", "属于候选.sun", "命中\ntrue\nfalse\n"),
    ("类型判断", "类型判断.sun", "true\ntrue\nfalse\ntrue\n"),
    ("文本拼接", "文本拼接.sun", "甲42\n42乙\n甲乙42\n"),
]

ILLEGAL = [
    ("类型判断未定义类型", "负例类型判断.sun", "SE1001"),
]


def _run_case(
    reporter,
    *,
    sun: Path,
    work: Path,
    index: int,
    name: str,
    filename: str,
    expected_stdout: str,
) -> None:
    source = HERE / "用例" / filename
    project = make_project(
        work / f"{index}", source, package_name="语言核心用例",
    )
    compiled, artifacts = build_project(sun, project, "windows-x86_64")
    if compiled.returncode != 0 or not artifacts:
        reporter.fail(
            f"{name} 构建",
            f"期望生成产物；实际 {detail_of(compiled)} 产物数={len(artifacts)}",
        )
        return
    reporter.ok(f"{name} 构建")
    ran = run_cmd([artifacts[0]], timeout=60)
    stdout = decode(ran.stdout)
    stderr = decode(ran.stderr)
    reporter.check(
        ran.returncode == 0 and stdout == expected_stdout and stderr == "",
        f"{name} 运行",
        (
            f"期望退出码 0 输出={expected_stdout!r} 标准错误=''；"
            f"实际退出码={ran.returncode} 输出={stdout!r} 标准错误={stderr!r}"
        ),
    )


def _illegal_case(
    reporter,
    *,
    sun: Path,
    name: str,
    filename: str,
    code: str,
) -> None:
    source = HERE / "用例" / filename
    checked = run_cmd(
        [
            sun,
            "check",
            "--backend",
            "原生",
            "--target",
            "windows-x86_64",
            "--profile",
            "debug",
            source,
        ]
    )
    diags = parse_diagnostics(checked)
    codes = [str(d.get("code", "")) for d in diags]
    has_error = any(d.get("severity") == "error" for d in diags)
    reporter.check(
        checked.returncode != 0 and has_error and code in codes,
        f"{name} 诊断",
        f"期望诊断码 {code} 且非零退出；实际 {detail_of(checked)}",
    )


def main() -> int:
    try:
        sun = resolve_sun()
    except RuntimeError as exc:
        print(str(exc), file=sys.stderr)
        return 2
    reporter = Reporter("语言核心编译/运行对照")
    with WorkDir("langcore") as work:
        tasks = [
            partial(
                _run_case,
                sun=sun,
                work=work,
                index=index,
                name=name,
                filename=filename,
                expected_stdout=expected_stdout,
            )
            for index, (name, filename, expected_stdout) in enumerate(CASES)
        ]
        tasks.extend(
            partial(
                _illegal_case,
                sun=sun,
                name=name,
                filename=filename,
                code=code,
            )
            for name, filename, code in ILLEGAL
        )
        并发执行(reporter, tasks)
    return reporter.finish()


if __name__ == "__main__":
    raise SystemExit(main())
