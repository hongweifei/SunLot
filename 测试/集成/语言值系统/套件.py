#!/usr/bin/env python3
"""语言值系统套件：细化类型、前向返回推断与任意动态值。

覆盖：
- 编译时细化类型校验的通过与拒绝；
- 细化链逐层校验；
- 运行时细化类型声明与绑定；
- 未标注返回类型的单级前向推断；
- 未标注函数无基准自环的不可推断诊断；
- `任意` 参与输出与未标注表的动态放宽检查。
"""

from __future__ import annotations

import sys
from pathlib import Path

from 辅助 import Reporter, WorkDir, build_project, decode, detail_of, make_project, resolve_sun, run_cmd  # noqa: E402

HERE = Path(__file__).resolve().parent
CASES = HERE / "用例"

COMPILE_TIME_OK = """
素数基于整数，数在编译时校验：
    如果数小于二：
        返回假。
    试（整数）为二，
    当试乘试小于等于数时：
        如果数除以试的余数等于零：
            返回假。
        试变为试加一。
    返回真。
甲（素数）为十七。
输出甲。
"""

COMPILE_TIME_FAIL = """
素数基于整数，数在编译时校验：
    如果数小于二：
        返回假。
    试（整数）为二，
    当试乘试小于等于数时：
        如果数除以试的余数等于零：
            返回假。
        试变为试加一。
    返回真。
乙（素数）为四。
"""

RUNTIME_DECL = """
偶数基于整数，数在运行时校验：
    返回数除以二的余数等于零。
甲（偶数）为四。
输出甲。
"""

CHAIN_FAIL = """
正数基于数值，值在编译时校验：
    返回值大于零。
含十基于正数，值在编译时校验：
    返回值小于十。
甲（含十）为十五。
"""

FORWARD_INFER = """
平方函数接受甲（数值）：
    返回甲乘甲。
输出以五求平方。
"""

SELF_CYCLE = """
自环函数接受甲（整数）：
    返回求甲的自环。
"""

ANY_OUTPUT = """
甲（任意）为三。
输出甲。
"""

UNTYPED_TABLE = """
数列为表：一、二。
数列追加“文”。
输出数列。
"""


def check_source(sun, work, name: str, text: str, expect_diagnostics: bool):
    source = work / f"{name}.sun"
    source.write_text("#语言 中文\n" + text, encoding="utf-8")
    completed = run_cmd(
        [sun, "check", "--backend", "原生", "--target", "windows-x86_64", source]
    )
    diagnostics = decode(completed.stdout) + decode(completed.stderr)
    if expect_diagnostics:
        return completed.returncode != 0 and "message" in diagnostics, diagnostics
    return completed.returncode == 0 and "message" not in diagnostics, diagnostics


def main() -> int:
    try:
        sun = resolve_sun()
    except RuntimeError as exc:
        print(str(exc), file=sys.stderr)
        return 2
    reporter = Reporter("语言值系统")
    with WorkDir("values") as work:
        for name, text, expect_diagnostics in (
            ("细化编译时通过", COMPILE_TIME_OK, False),
            ("细化编译时拒绝", COMPILE_TIME_FAIL, True),
            ("细化链拒绝", CHAIN_FAIL, True),
            ("细化运行时声明", RUNTIME_DECL, False),
            ("前向推断", FORWARD_INFER, False),
            ("无基准自环", SELF_CYCLE, True),
            ("任意输出", ANY_OUTPUT, False),
            ("未标注表放宽", UNTYPED_TABLE, False),
        ):
            ok, diagnostics = check_source(sun, work, name, text, expect_diagnostics)
            reporter.check(ok, f"{name} 检查", diagnostics[-400:])
        for name, source_text, expected_stdout in (
            ("细化编译时求值", COMPILE_TIME_OK, "17\n"),
            ("前向推断运行", FORWARD_INFER, "25.000000\n"),
        ):
            project = make_project(
                work / name, CASES / "占位.sun", package_name="语言值用例"
            )
            (project / "src" / "main.sun").write_text(
                "#语言 中文\n" + source_text, encoding="utf-8"
            )
            completed, artifacts = build_project(sun, project, "windows-x86_64")
            if completed.returncode != 0 or not artifacts:
                reporter.fail(f"{name} 构建", detail_of(completed))
                continue
            ran = run_cmd([artifacts[0]], timeout=60)
            reporter.check(
                ran.returncode == 0 and decode(ran.stdout) == expected_stdout,
                f"{name} 运行",
                f"退出码={ran.returncode} 输出={decode(ran.stdout)!r}",
            )
    return reporter.finish()


if __name__ == "__main__":
    raise SystemExit(main())
