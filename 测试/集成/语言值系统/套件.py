#!/usr/bin/env python3
"""语言值系统套件：细化类型、前向返回推断与任意动态值。

覆盖：
- 编译时细化类型校验接受完整语句组谓词并在字面量绑定处求值；
- 编译时细化拒绝非法值、细化链逐层拒绝；
- 运行时细化类型声明、绑定校验与细化链运行时错误（R1001）；
- `是` 判定按校验谓词生效，`不是` 取反；
- 未标注返回类型的单级前向推断与无基准自环诊断；
- 省略参数类型按 `任意` 执行动态运算；
- `任意` 输出、非法动态运算 R1001、未标注表动态放宽与显式标注严格拒绝。
"""

from __future__ import annotations

import sys
from pathlib import Path

from 辅助 import (  # noqa: E402
    Reporter,
    WorkDir,
    build_project,
    decode,
    detail_of,
    make_project,
    resolve_sun,
    run_cmd,
    write_file,
)

HERE = Path(__file__).resolve().parent
CASES = HERE / "用例"

PLACEHOLDER = "#语言 中文\n输出“占位”。\n"

PRIME_PREDICATE = """素数基于整数，数在{mode}校验：
    如果数小于二：
        返回假。
    试（整数）为二，
    当试乘试小于等于数时：
        如果数除以试的余数等于零：
            返回假。
        试变为试加一。
    返回真。
"""

COMPILE_TIME_OK = PRIME_PREDICATE.format(mode="编译时") + "甲（素数）为十七。\n输出甲。\n"

COMPILE_TIME_FAIL = PRIME_PREDICATE.format(mode="编译时") + "乙（素数）为四。\n"

RUNTIME_OK = PRIME_PREDICATE.format(mode="运行时") + "甲（素数）为十七。\n输出甲。\n"

RUNTIME_VIOLATION = PRIME_PREDICATE.format(mode="运行时") + "乙（素数）为四。\n输出乙。\n"

COMPILE_TIME_CHAIN = """正数基于数值，值在编译时校验：
    返回值大于零。
含十基于正数，值在编译时校验：
    返回值小于十。
甲（含十）为十五。
"""

RUNTIME_CHAIN_OK = """偶基于整数，数在运行时校验：
    返回数除以二的余数等于零。
含四偶基于偶，数在运行时校验：
    返回数小于四。
甲（含四偶）为二。
输出甲。
"""

RUNTIME_CHAIN_VIOLATION = """偶基于整数，数在运行时校验：
    返回数除以二的余数等于零。
甲（偶）为三。
输出“不应到达”。
"""

IS_JUDGMENT = """偶数基于整数，数在运行时校验：
    返回数除以二的余数等于零。
四（整数）为四。
三（整数）为三。
如果四是偶数：
    输出“四是偶数”。
如果三不是偶数：
    输出“三不是偶数”。
"""

FORWARD_INFER = """平方函数接受甲（数值）：
    返回甲乘甲。
输出以五求平方。
"""

SELF_CYCLE = """自环函数接受甲（整数）：
    返回求甲的自环。
"""

OMITTED_PARAMS = """加一函数接受甲：
    返回甲加一。
输出以三求加一。
"""

ANY_OUTPUT = """甲（任意）为三。
输出甲。
"""

ANY_ARITHMETIC = """甲（任意）为“文”。
输出甲减一。
"""

UNTYPED_TABLE = """数列为表：一、二。
数列追加“文”。
输出数列。
"""

TYPED_TABLE_STRICT = """数列（表（整数））为表：一、二。
数列追加“文”。
"""


def check_source(sun, work: Path, name: str, text: str, expect_diagnostics: bool):
    source = work / f"{name}.sun"
    source.write_text("#语言 中文\n" + text, encoding="utf-8")
    completed = run_cmd(
        [sun, "check", "--backend", "原生", "--target", "windows-x86_64", source]
    )
    diagnostics = decode(completed.stdout) + decode(completed.stderr)
    if expect_diagnostics:
        return completed.returncode != 0 and "message" in diagnostics, diagnostics
    return completed.returncode == 0 and "message" not in diagnostics, diagnostics


def build_and_run(sun, work: Path, name: str, text: str):
    project = make_project(work / name, CASES / "占位.sun", package_name="语言值用例")
    (project / "src" / "main.sun").write_text(
        "#语言 中文\n" + text, encoding="utf-8"
    )
    completed, artifacts = build_project(sun, project, "windows-x86_64")
    if completed.returncode != 0 or not artifacts:
        return None, detail_of(completed)
    ran = run_cmd([artifacts[0]], timeout=60)
    return (ran.returncode, decode(ran.stdout), decode(ran.stderr)), ""


def main() -> int:
    try:
        sun = resolve_sun()
    except RuntimeError as exc:
        print(str(exc), file=sys.stderr)
        return 2
    reporter = Reporter("语言值系统")
    write_file(CASES / "占位.sun", PLACEHOLDER)
    with WorkDir("values") as work:
        for name, text, expect_diagnostics in (
            ("细化编译时通过", COMPILE_TIME_OK, False),
            ("细化编译时拒绝", COMPILE_TIME_FAIL, True),
            ("细化链拒绝", COMPILE_TIME_CHAIN, True),
            ("细化运行时声明", RUNTIME_OK, False),
            ("前向推断", FORWARD_INFER, False),
            ("无基准自环", SELF_CYCLE, True),
            ("省略参数类型", OMITTED_PARAMS, False),
            ("任意输出", ANY_OUTPUT, False),
            ("任意动态运算", ANY_ARITHMETIC, False),
            ("未标注表放宽", UNTYPED_TABLE, False),
            ("标注表严格", TYPED_TABLE_STRICT, True),
        ):
            ok, diagnostics = check_source(sun, work, name, text, expect_diagnostics)
            reporter.check(ok, f"{name} 检查", diagnostics[-400:])
        for name, text, expected_code, expected_stdout in (
            ("细化编译时求值", COMPILE_TIME_OK, 0, "17\n"),
            ("细化运行时通过", RUNTIME_OK, 0, "17\n"),
            ("细化运行时拒绝", RUNTIME_VIOLATION, 1, None),
            ("细化运行时链通过", RUNTIME_CHAIN_OK, 0, "2\n"),
            ("细化运行时链拒绝", RUNTIME_CHAIN_VIOLATION, 1, None),
            ("是判定", IS_JUDGMENT, 0, "四是偶数\n三不是偶数\n"),
            ("前向推断运行", FORWARD_INFER, 0, "25.000000\n"),
            ("省略参数运行", OMITTED_PARAMS, 0, "4\n"),
            ("任意输出运行", ANY_OUTPUT, 0, "3\n"),
            ("任意动态错误", ANY_ARITHMETIC, 1, None),
            ("未标注表运行", UNTYPED_TABLE, 0, "表：1、2、文\n"),
        ):
            outcome, failure = build_and_run(sun, work, name, text)
            if outcome is None:
                reporter.fail(f"{name} 构建", failure)
                continue
            code, stdout, stderr = outcome
            if expected_stdout is None:
                detail = (stdout + stderr)[-200:]
                reporter.check(
                    code == expected_code and "R1001" in (stdout + stderr),
                    f"{name} 运行",
                    f"退出码={code} 输出={detail!r}",
                )
            else:
                reporter.check(
                    code == expected_code and stdout == expected_stdout,
                    f"{name} 运行",
                    f"退出码={code} 输出={stdout!r}",
                )
    return reporter.finish()


if __name__ == "__main__":
    raise SystemExit(main())
