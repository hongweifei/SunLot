#!/usr/bin/env python3
"""内建原语编译/运行对照测试。

对十个内建名功能族各提供合法与非法测试样例：
- 合法：`sun check` 通过，使用一体化 `sun build` 生成 Windows/Linux 目标并运行核对；
- 非法：`sun check` 产生明确诊断并以非零退出码结束。
297 项内建名表完整性与功能族归属由同目录 MoonBit 测试覆盖。

环境：`SUN_BIN` 可指定一体化 sun；未设置时使用仓库 `_build` 下 moon build 产出路径。
Linux 产物经 WSL 运行。构建产物写入 `测试/target/sunlot-tests/builtins/` 并清理。
"""

from __future__ import annotations

import sys
from functools import partial
from pathlib import Path

from 辅助 import (  # noqa: E402
    并发执行,
    selected_targets,
    Reporter,
    WorkDir,
    build_project,
    decode,
    detail_of,
    make_project,
    parse_diagnostics,
    resolve_sun,
    run_cmd,
    run_wsl,
    wsl_available,
)

HERE = Path(__file__).resolve().parent
LEGAL_DIR = HERE / "用例" / "合法"
ILLEGAL_DIR = HERE / "用例" / "非法"

LEGAL = [
    ("全局与运行", "全局与运行.sun", "运行\n"),
    ("布尔、字符与8/16位转换", "布尔字符.mbt", "true\nfalse\n"),
    ("有符号32/64位整数", "有符号整数.mbt", "14\n"),
    (
        "无符号32/64位整数",
        "无符号整数.mbt",
        "3\n18446744073709551614\n1\n18446744073709551614\n"
        "1\n18446744073709551614\n0\n1\n",
    ),
    ("双精度浮点", "双精度浮点.mbt", ""),
    (
        "双精度浮点位模式",
        "双精度浮点位模式.mbt",
        "3.5\n-1250.25\n0.125\n3.5\n-1250.25\n0.125\n"
        "3.5\n-1250.25\n0.125\n",
    ),
    ("泛型实例构造", "泛型实例构造.mbt", "3\n8\n1\n2\n8\n"),
    (
        "十六进制浮点与宽整数字面量",
        "十六进制浮点.mbt",
        "3\n0.125\n3.141592653589793\n18446744069414584320\n18446744073709551615\n-192\n",
    ),
    ("字符串与字符串视图", "字符串.sun", "甲乙\n"),
    ("字节串与字节视图", "字节串.mbt", "2\n"),
    ("数组与定长数组", "数组与定长数组.mbt", "1\n3\n3\n"),
    (
        "定长表期望类型",
        "定长表期望类型.mbt",
        "1\n2\n4\n6\n9\n1\n",
    ),
    ("数组视图", "数组视图.mbt", "2\n"),
    ("128位向量", "128位向量.mbt", "3\n4\n4609434218613702656\n4609434218613702656\n"),
]

ILLEGAL = [
    ("全局与运行", "全局与运行.sun"),
    ("布尔、字符与8/16位转换", "布尔字符.sun"),
    ("有符号32/64位整数", "有符号整数.sun"),
    ("无符号32/64位整数", "无符号整数.sun"),
    ("双精度浮点", "双精度浮点.sun"),
    ("字符串与字符串视图", "字符串.sun"),
    ("字节串与字节视图", "字节串.mbt"),
    ("数组与定长数组", "数组与定长数组.mbt"),
    ("数组视图", "数组视图.mbt"),
    ("128位向量", "128位向量.mbt"),
]


def _legal_case(
    reporter,
    *,
    sun: Path,
    work: Path,
    index: int,
    family: str,
    filename: str,
    expected_stdout: str,
    targets,
) -> None:
    source = LEGAL_DIR / filename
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
    if checked.returncode == 0 and not parse_diagnostics(checked):
        reporter.ok(f"{family} 合法 check")
    else:
        reporter.fail(
            f"{family} 合法 check",
            f"期望退出码 0 且无诊断；实际 {detail_of(checked)}",
        )
        return
    for target, use_wsl in targets:
        project = make_project(
            work / f"{index}_{target.split('-')[0]}",
            source,
            package_name="内建用例",
        )
        compiled, artifacts = build_project(sun, project, target)
        if compiled.returncode != 0 or not artifacts:
            reporter.fail(
                f"{family} 合法 {target} 编译",
                f"期望生成产物；实际 {detail_of(compiled)} 产物数={len(artifacts)}",
            )
            continue
        reporter.ok(f"{family} 合法 {target} 编译")
        exe = artifacts[0]
        if use_wsl and not wsl_available():
            reporter.fail(f"{family} 合法 {target} 运行", "环境缺少 wsl.exe")
            continue
        ran = run_wsl(exe, timeout=60) if use_wsl else run_cmd([exe], timeout=60)
        stdout = decode(ran.stdout)
        stderr = decode(ran.stderr)
        ok = ran.returncode == 0 and stdout == expected_stdout and stderr == ""
        reporter.check(
            ok,
            f"{family} 合法 {target} 运行",
            (
                f"期望退出码 0 输出={expected_stdout!r} 标准错误=''；"
                f"实际退出码={ran.returncode} 输出={stdout!r} 标准错误={stderr!r}"
            ),
        )


def _illegal_case(
    reporter,
    *,
    sun: Path,
    family: str,
    filename: str,
) -> None:
    source = ILLEGAL_DIR / filename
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
    code_ok = bool(codes) and (
        codes[0].startswith("SL") or codes[0].startswith("SE")
    )
    reporter.check(
        checked.returncode != 0 and has_error and code_ok,
        f"{family} 非法诊断",
        f"期望非零退出且返回 SL/SE 诊断；实际 {detail_of(checked)}",
    )


def main() -> int:
    try:
        sun = resolve_sun()
    except RuntimeError as exc:
        print(str(exc), file=sys.stderr)
        return 2
    reporter = Reporter("内建原语编译/运行对照")
    with WorkDir("builtins") as work:
        targets = selected_targets(
            (("windows-x86_64", False), ("linux-x86_64", True))
        )
        tasks = [
            partial(
                _legal_case,
                sun=sun,
                work=work,
                index=index,
                family=family,
                filename=filename,
                expected_stdout=expected_stdout,
                targets=targets,
            )
            for index, (family, filename, expected_stdout) in enumerate(LEGAL)
        ]
        tasks.extend(
            partial(_illegal_case, sun=sun, family=family, filename=filename)
            for family, filename in ILLEGAL
        )
        并发执行(reporter, tasks)
    return reporter.finish()


if __name__ == "__main__":
    raise SystemExit(main())
